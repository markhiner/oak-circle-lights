import SwiftUI
import Combine
import CryptoKit

private let AppTextColor = Color(.sRGB, red: 134.0/255.0, green: 178.0/255.0, blue: 88.0/255.0, opacity: 1)

// MARK: - Secrets (read from Info.plist)
enum AppSecrets {
    // Add these keys to your target’s Info.plist:
    // TUYA_ACCESS_ID, TUYA_ACCESS_KEY, TUYA_ENDPOINT, TUYA_UID
    static let accessId  = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ACCESS_ID") as? String) ?? ""
    static let accessKey = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ACCESS_KEY") as? String) ?? ""
    static let endpoint  = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ENDPOINT") as? String) ?? "https://openapi.tuyaus.com"
    static let uid       = (Bundle.main.object(forInfoDictionaryKey: "TUYA_UID") as? String) ?? ""
}

// MARK: - Models
struct TuyaDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    let online: Bool
}

// MARK: - Tuya API (v2 signing)
@MainActor
final class TuyaService: ObservableObject {
    @Published var devices: [TuyaDevice] = []
    @Published var busy: Bool = false
    @Published var log: [String] = [] { didSet { if verbose, let last = log.last { print(last) } } }
    @Published var verbose: Bool = true

    // MARK: - Standardized action logging
    static let actionTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df
    }()

    /// Logs a standardized action line like: ROOM/SUBJECT/SETTING/4500K at 15:36
    /// - Parameters:
    ///   - room: Room name (e.g., "Parlor").
    ///   - subject: Light or control name (e.g., "Reading", "Control").
    ///   - setting: Setting label (e.g., "Medium", "75%", "Off").
    ///   - kelvin: Optional color temperature in Kelvin.
    ///   - percent: Optional brightness percent (0-100). If provided and `setting` doesn't already contain a `%`, this will be appended into the setting string.
    ///   - now: Timestamp for the log; defaults to `Date()`.
    public func logAction(room: String, subject: String, setting: String, kelvin: Int?, percent: Int? = nil, now: Date = Date()) {
        var settingText = setting
        if let p = percent, !settingText.contains("%") {
            settingText = "\(p)%"
        }
        let roomText = room.uppercased()
        let subjectText = subject.uppercased()
        let settingUpper = settingText.uppercased()
        let time = TuyaService.actionTimeFormatter.string(from: now)
        let kelvinText = kelvin != nil ? "/\(kelvin!)K" : ""
        let line = "\(roomText)/\(subjectText)/\(settingUpper)\(kelvinText) at \(time)"
        self.log.append(line)
    }

    private var accessToken: String?

    // signing
    private func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format:"%02x",$0) }.joined()
    }
    private func hmacSHA256Hex(key: String, message: String) -> String {
        let k = SymmetricKey(data: Data(key.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: k)
        return mac.map { String(format:"%02x",$0) }.joined().uppercased()
    }
    private func stringToSign(method: String, pathWithQuery: String, body: Data?) -> String {
        "\(method.uppercased())\n\(sha256Hex(body ?? Data()))\n\n\(pathWithQuery)"
    }

    private func preview(_ data: Data, limit: Int = 400) -> String {
        if data.isEmpty { return "<empty>" }
        let s = String(data: data.prefix(limit), encoding: .utf8) ?? "<non-utf8>"
        return s
    }

    private func headers(method: String, path: String, body: Data?) -> [String:String] {
        let t = String(Int(Date().timeIntervalSince1970 * 1000))
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let sts = stringToSign(method: method, pathWithQuery: path, body: body)
        let token = accessToken ?? ""
        let payload = AppSecrets.accessId + token + t + nonce + sts
        let sign = hmacSHA256Hex(key: AppSecrets.accessKey, message: payload)
        var h = ["client_id": AppSecrets.accessId,
                 "sign": sign, "t": t,
                 "sign_method": "HMAC-SHA256", "nonce": nonce]
        if !token.isEmpty { h["access_token"] = token }
        if method != "GET" { h["Content-Type"] = "application/json" }
        return h
    }
    private func request<T:Decodable>(_ method: String, _ path: String, body: Data? = nil, as: T.Type) async throws -> T {
        guard let url = URL(string: AppSecrets.endpoint + path) else { throw URLError(.badURL) }
        let isTokenEndpoint = path.hasPrefix("/v1.0/token")
        var lastError: Error?

        // Try the request up to 2 times. If the first attempt gets a 401, refresh the token and retry once.
        for attempt in 0..<2 {
            var r = URLRequest(url: url, timeoutInterval: 15)
            r.httpMethod = method
            r.httpBody = body
            headers(method: method, path: path, body: body).forEach { r.addValue($1, forHTTPHeaderField: $0) }

            if verbose {
                let bodyPreview = body.map { preview($0, limit: 300) } ?? "<no body>"
                self.log.append("➡️ \(method) \(path)\n\(bodyPreview)")
            }

            do {
                let (data, resp) = try await URLSession.shared.data(for: r)
                let status = (resp as? HTTPURLResponse)?.statusCode ?? -1

                if verbose {
                    self.log.append("⬅️ \(method) \(path) [\(status)] \(data.count)B\n\(preview(data))")
                }

                if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    if http.statusCode == 401 && attempt == 0 && !isTokenEndpoint {
                        // Token likely expired/invalid; clear and refresh, then retry once.
                        self.accessToken = nil
                        if verbose { self.log.append("🔄 Access token invalid/expired. Refreshing token and retrying...") }
                        do {
                            _ = try await ensureToken()
                        } catch {
                            lastError = error
                            break
                        }
                        continue
                    }
                    let dump = String(data: data, encoding: .utf8) ?? ""
                    throw NSError(domain: "TuyaHTTP", code: status, userInfo: [NSLocalizedDescriptionKey: dump])
                }

                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                // Network or decoding error. If this is the first attempt and not the token endpoint, try refreshing token and retrying once.
                if attempt == 0 && !isTokenEndpoint {
                    if accessToken != nil {
                        self.accessToken = nil
                        if verbose { self.log.append("🔄 Network error encountered. Attempting token refresh and retry...") }
                        do {
                            _ = try await ensureToken()
                        } catch {
                            lastError = error
                            break
                        }
                        continue
                    }
                }
                lastError = error
                break
            }
        }

        throw lastError ?? URLError(.unknown)
    }

    struct TokenResp: Decodable { let success: Bool; let result: TokenResult?; let msg: String? }
    struct TokenResult: Decodable { let access_token: String }

    @discardableResult
    func ensureToken() async throws -> String {
        if let tok = accessToken { return tok }
        let resp = try await request("GET", "/v1.0/token?grant_type=1", as: TokenResp.self)
        guard resp.success, let tok = resp.result?.access_token else {
            throw NSError(domain: "Tuya", code: 1, userInfo: [NSLocalizedDescriptionKey: resp.msg ?? "Token error"])
        }
        accessToken = tok
        if verbose { self.log.append("🔐 Tuya token acquired") }
        return tok
    }

    struct ListDevicesResp: Decodable {
        let success: Bool
        let result: DevicesResult?
        let msg: String?
    }
    struct DevicesResult: Decodable {
        let list: [TuyaItem]
        init(from decoder: Decoder) throws {
            // Tuya returns either { "list": [...] } or an array directly
            let single = try decoder.singleValueContainer()
            if let arr = try? single.decode([TuyaItem].self) {
                self.list = arr
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.list = (try? c.decode([TuyaItem].self, forKey: .list)) ?? []
        }
        enum CodingKeys: String, CodingKey { case list }
    }
    struct TuyaItem: Decodable {
        let id: String
        let name: String
        let category: String
        let online: Bool?
    }

    func refreshDevices() async {
        guard !AppSecrets.accessId.isEmpty,
              !AppSecrets.accessKey.isEmpty,
              !AppSecrets.uid.isEmpty,
              !AppSecrets.endpoint.isEmpty else {
            self.log.append("⚠️ Fill TUYA_ACCESS_ID / TUYA_ACCESS_KEY / TUYA_UID / TUYA_ENDPOINT in Info.plist.")
            return
        }
        do {
            busy = true
            try await ensureToken()
            let path = "/v1.0/users/\(AppSecrets.uid)/devices?page_no=1&page_size=200"
            let resp = try await request("GET", path, as: ListDevicesResp.self)
            guard resp.success, let items = resp.result?.list else {
                throw NSError(domain: "Tuya", code: 2, userInfo: [NSLocalizedDescriptionKey: resp.msg ?? "List devices failed"])
            }
            let mapped = items.map { TuyaDevice(id: $0.id, name: $0.name, category: $0.category, online: $0.online ?? false) }
            let total = mapped.count
            // only lights: dj (bulb), dd (strip)
            let lights = mapped.filter { ["dj","dd"].contains($0.category) }
            self.devices = lights.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.log.append("🟢 \(lights.count)/\(total) Lights Online")
        } catch {
            self.log.append("❌ \(error.localizedDescription)")
        }
        busy = false
    }

    // MARK: Commands
    private func postCommands(_ deviceId: String, commands: [[String: Any]]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["commands": commands], options: [])
        struct CmdResp: Decodable { let success: Bool; let msg: String? }
        try await ensureToken()
        let resp = try await request("POST", "/v1.0/devices/\(deviceId)/commands", body: body, as: CmdResp.self)
        guard resp.success else {
            throw NSError(domain: "TuyaCmd", code: 3, userInfo: [NSLocalizedDescriptionKey: resp.msg ?? "Command failed"])
        }
    }

    private func kelvinToTempValue(_ k: Int) -> Int {
        let KMIN = 2700, KMAX = 6500
        let clamped = max(KMIN, min(KMAX, k))
        return Int(round(Double(clamped - KMIN) / Double(KMAX - KMIN) * 1000.0))
    }
    private func pctTo1000(_ p: Int) -> Int { max(0, min(1000, Int(round(Double(p) * 10.0)))) }

    func setWhite(_ deviceId: String, kelvin: Int, brightnessPct: Int) async {
        let name = self.devices.first(where: { $0.id == deviceId })?.name ?? deviceId
        do {
            try await postCommands(deviceId, commands: [
                ["code": "switch_led", "value": true],
                ["code": "work_mode",  "value": "white"],
                ["code": "bright_value_v2", "value": pctTo1000(brightnessPct)],
                ["code": "temp_value_v2",   "value": kelvinToTempValue(kelvin)]
            ])
            let level: String = (brightnessPct >= 80) ? "High" : (brightnessPct >= 40) ? "Medium" : (brightnessPct > 0) ? "Dim" : "Off"
            self.log.append("✅ \(name) On: \(level) • \(kelvin)K")
        } catch {
            if verbose { self.log.append("⚠️ \(name) v2 DPs failed, trying legacy codes...") }
            do {
                try await postCommands(deviceId, commands: [
                    ["code": "switch_led", "value": true],
                    ["code": "work_mode",  "value": "white"],
                    ["code": "bright_value", "value": max(0, min(1000, pctTo1000(brightnessPct)))],
                    ["code": "temp_value",   "value": kelvinToTempValue(kelvin)]
                ])
                self.log.append("✅ \(name) On (legacy) • \(kelvin)K")
            } catch {
                if verbose { self.log.append("⚠️ \(name) legacy with switch_led failed, trying 'switch'...") }
                do {
                    try await postCommands(deviceId, commands: [
                        ["code": "switch", "value": true],
                        ["code": "work_mode",  "value": "white"],
                        ["code": "bright_value", "value": max(0, min(1000, pctTo1000(brightnessPct)))],
                        ["code": "temp_value",   "value": kelvinToTempValue(kelvin)]
                    ])
                    self.log.append("✅ \(name) On (switch) • \(kelvin)K")
                } catch {
                    self.log.append("❌ \(name) is offline")
                }
            }
        }
    }

    func setColour(_ deviceId: String, h: Int, s: Int, v: Int) async {
        // colour payload LAST, then resend colour DP; fallback to US spelling if needed
        let hsvObj: [String: Any] = ["h": (h % 360), "s": s, "v": v]
        let hsvStr = String(data: try! JSONSerialization.data(withJSONObject: hsvObj), encoding: .utf8)!
        do {
            try await postCommands(deviceId, commands: [
                ["code": "switch_led", "value": true],
                ["code": "work_mode",  "value": "colour"],
                ["code": "colour_data_v2", "value": hsvStr]
            ])
            try await Task.sleep(nanoseconds: 80_000_000)
            try await postCommands(deviceId, commands: [
                ["code": "colour_data_v2", "value": hsvStr]
            ])
            let name = self.devices.first(where: { $0.id == deviceId })?.name ?? deviceId
            self.log.append("✅ \(name) Color set")
        } catch {
            if verbose { self.log.append("⚠️ Colour failed with 'colour_data_v2', trying 'color_data_v2'...") }
            do {
                try await postCommands(deviceId, commands: [
                    ["code": "switch_led", "value": true],
                    ["code": "work_mode",  "value": "colour"],
                    ["code": "color_data_v2", "value": hsvStr]
                ])
                try await Task.sleep(nanoseconds: 80_000_000)
                try await postCommands(deviceId, commands: [
                    ["code": "color_data_v2", "value": hsvStr]
                ])
                let name = self.devices.first(where: { $0.id == deviceId })?.name ?? deviceId
                self.log.append("✅ \(name) Color set")
            } catch {
                let name = self.devices.first(where: { $0.id == deviceId })?.name ?? deviceId
                self.log.append("❌ \(name) is offline")
            }
        }
    }

    func setOff(_ deviceId: String) async {
        let name = self.devices.first(where: { $0.id == deviceId })?.name ?? deviceId
        do {
            try await postCommands(deviceId, commands: [ ["code": "switch_led", "value": false] ])
            self.log.append("✅ \(name) Off")
        } catch {
            if verbose { self.log.append("⚠️ \(name) switch_led failed, trying 'switch'...") }
            do {
                try await postCommands(deviceId, commands: [ ["code": "switch", "value": false] ])
                self.log.append("✅ \(name) Off")
            } catch {
                self.log.append("❌ \(name) is offline")
            }
        }
    }

    // MARK: Status
    struct DeviceStatusResp: Decodable {
        let success: Bool
        let result: [StatusItem]?
        let msg: String?
    }
    struct StatusItem: Decodable {
        let code: String
        let valueBool: Bool?
        enum CodingKeys: String, CodingKey { case code, value }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            code = try c.decode(String.self, forKey: .code)
            if let b = try? c.decode(Bool.self, forKey: .value) {
                valueBool = b
            } else {
                valueBool = nil
            }
        }
    }

    /// Fetches the `switch_led` state for a single device. Returns true/false if known, or nil on failure.
    func fetchSwitchState(for deviceId: String) async -> Bool? {
        do {
            try await ensureToken()
            let resp = try await request("GET", "/v1.0/devices/\(deviceId)/status", as: DeviceStatusResp.self)
            guard resp.success, let list = resp.result else { return nil }
            if let s = list.first(where: { $0.code == "switch_led" || $0.code == "switch" }) {
                return s.valueBool
            }
        } catch {
            #if DEBUG
            print("[TuyaService] fetchSwitchState error for \(deviceId): \(error)")
            #endif
        }
        return nil
    }

    /// Concurrently fetches on/off states for a set of device IDs.
    func fetchInitialOnStates(for ids: [String]) async -> [String: Bool] {
        var result: [String: Bool] = [:]
        await withTaskGroup(of: (String, Bool?).self) { group in
            for id in ids {
                group.addTask { (id, await self.fetchSwitchState(for: id)) }
            }
            for await (id, state) in group {
                if let s = state { result[id] = s }
            }
        }
        return result
    }

    // MARK: Parlor/grouping metadata
    private var parlorIDs: [String: String] = [
        "Parlor spot": "eb69f56e4889efce09wbsv",
        "Parlor Tall": "eb7ac3ca70233e207ebcer",
        "Parlor Ceiling 2": "eb9175e418fef3055ebkxr",
        "Parlor Ceiling 4": "eb931a6602c49c4d09hfpu",
        "Parlor Tall 2": "eb84a06cfcc5f19a5awj6a",
        "Parlor Ceiling 3": "eb371bd30d8d5911a49iwg",
        "Parlor Ceiling 5": "eb4a5b6ba52a4c8268sujr",
        "Parlor Reading": "eb3a1568577b8e3d7bcepd",
        "Parlor Table": "eb88cf768ce267abe5a1uo",
        "Parlor Ceiling 1": "eba22fb4c47e17b3b82our"
    ]

    private let ceilingNames: Set<String> = [
        "Parlor Ceiling 1","Parlor Ceiling 2","Parlor Ceiling 3",
        "Parlor Ceiling 4","Parlor Ceiling 5","Parlor Ceiling 6"
    ]
    private let tallNames: Set<String> = [
        "Parlor Tall","Parlor Tall 2"
    ]

    public func groupedDevices(from devices: [TuyaDevice]) -> [TuyaDevice] {
        var ceilingDevices: [TuyaDevice] = []
        var tallDevices: [TuyaDevice] = []
        var others: [TuyaDevice] = []

        for d in devices {
            if ceilingNames.contains(d.name) {
                ceilingDevices.append(d)
            } else if tallNames.contains(d.name) {
                tallDevices.append(d)
            } else {
                others.append(d)
            }
        }

        var result: [TuyaDevice] = others

        if !ceilingDevices.isEmpty {
            let online = ceilingDevices.contains(where: { $0.online })
            let group = TuyaDevice(id: "GROUP_PARLOR_CEILING", name: "Parlor Ceiling", category: "group", online: online)
            result.append(group)
        }

        if !tallDevices.isEmpty {
            let online = tallDevices.contains(where: { $0.online })
            let group = TuyaDevice(id: "GROUP_PARLOR_TALL", name: "Parlor Tall", category: "group", online: online)
            result.append(group)
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func ids(for groupedId: String) -> [String] {
        switch groupedId {
        case "GROUP_PARLOR_CEILING":
            return devices.filter { ceilingNames.contains($0.name) }.map(\.id)
        case "GROUP_PARLOR_TALL":
            return devices.filter { tallNames.contains($0.name) }.map(\.id)
        case "READING_PLACEHOLDER":
            if let id = parlorIDs["Parlor Reading"] { return [id] } else { return [] }
        case "TABLE_PLACEHOLDER":
            if let id = parlorIDs["Parlor Table"] { return [id] } else { return [] }

        case "HALL_STRIP":
            return ["eb08448f96eb40caa0srtm"]
        case "HALL_TALL":
            return ["ebd80cf5b341344e14czun"]
        case "FRONT_PORCH":
            return ["eb4b9f0f9364cfd2d5fe2u"]
        case "HALL_CEILING":
            return ["eb4fb802ef18e4906b9hhu"]

        case "LIB_TABLE":
            return ["eb7110d37254bbb878fqhe"]
        case "LIBRARY_MAIN":
            return ["ebaa75464f480b41a4kwzm"]

        case "UPSTAIRS_BATH":
            return ["eb27a68a2280ad00feowyx"]
        case "EDISON":
            return ["eb71156455ed9e3ae6a56m"]
        case "ANN_BEDROOM":
            return ["ebc19a317ff6c726a3hzzz"]

        case "GROUP_MARK_CEILING":
            return [
                "eb769d0d341f66fd97ec6d", // Mark Ceiling (desk/door)
                "ebbd0f17a205687e34jlso", // Mark Ceiling (bed/window)
                "ebdaa37c3178e40fdfbzfe", // Bed (bed/window)
                "eb87651f8a853730cdcthb"  // Mark Ceiling (bed/door)
            ]
        default:
            return [groupedId]
        }
    }

    // MARK: - Room-specific Mood scenes

    func runParlorMood() async {
        // Convenience to fetch device IDs safely
        func id(_ name: String) -> String? { parlorIDs[name] }

        await withTaskGroup(of: Void.self) { group in
            if let did = id("Parlor spot") { group.addTask { await self.setColour(did, h: 245, s: 400, v: 1000) } }
            if let did = id("Parlor Tall") { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = id("Parlor Ceiling 2") { group.addTask { await self.setColour(did, h: 241, s: 500, v: 1000) } }
            if let did = id("Parlor Ceiling 4") { group.addTask { await self.setColour(did, h: 241, s: 500, v: 1000) } }
            if let did = id("Parlor Tall 2") { group.addTask { await self.setColour(did, h: 40,  s: 550, v: 550) } }
            if let did = id("Parlor Ceiling 3") { group.addTask { await self.setColour(did, h: 36,  s: 350, v: 350) } }
            if let did = id("Parlor Ceiling 5") { group.addTask { await self.setColour(did, h: 248, s: 500, v: 1000) } }
            if let did = id("Parlor Reading") { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = id("Parlor Table") { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = id("Parlor Ceiling 1") { group.addTask { await self.setWhite(did, kelvin: 5816, brightnessPct: 50) } }
        }
    }

    func runParlorLow() async {
        // Convenience to fetch device IDs safely
        func id(_ name: String) -> String? { parlorIDs[name] }

        // 1) Turn OFF all ceiling fixtures as per request
        let ceilingIds = ids(for: "GROUP_PARLOR_CEILING")
        await withTaskGroup(of: Void.self) { group in
            for did in ceilingIds {
                group.addTask { await self.setOff(did) }
            }
        }

        // 2) Apply specific settings per fixture
        await withTaskGroup(of: Void.self) { group in
            if let did = id("Parlor spot") {
                // Colour: HSV 118,610,1000
                group.addTask { await self.setColour(did, h: 118, s: 610, v: 1000) }
            }
            if let did = id("Parlor Tall") {
                // White: 3000K @ 5%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 5) }
            }
            if let did = id("Parlor Tall 2") {
                // White: 4379K @ 5%
                group.addTask { await self.setWhite(did, kelvin: 4379, brightnessPct: 5) }
            }
            if let did = id("Parlor Table") {
                // White: 3000K @ 15%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 15) }
            }
            if let did = id("Parlor Reading") {
                // White: 3000K @ 15%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 15) }
            }
        }
    }

    func runParlorMedium() async {
        // Convenience to fetch device IDs safely
        func id(_ name: String) -> String? { parlorIDs[name] }

        // Per-device white settings for Parlor Medium
        await withTaskGroup(of: Void.self) { group in
            if let did = id("Parlor Tall") {
                // White: 3000K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 20) }
            }
            if let did = id("Parlor Tall 2") {
                // White: 3000K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 20) }
            }
            if let did = id("Parlor Ceiling 2") {
                // White: 3517K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) }
            }
            if let did = id("Parlor Ceiling 3") {
                // White: 3517K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) }
            }
            if let did = id("Parlor Ceiling 4") {
                // White: 3517K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) }
            }
            if let did = id("Parlor Ceiling 5") {
                // White: 3517K @ 20%
                group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) }
            }
            if let did = id("Parlor spot") {
                // White: 4083K @ 50%
                group.addTask { await self.setWhite(did, kelvin: 4083, brightnessPct: 50) }
            }
            if let did = id("Parlor Table") {
                // White: 3000K @ 35%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 35) }
            }
            if let did = id("Parlor Reading") {
                // White: 3000K @ 35%
                group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 35) }
            }
        }
    }

    func runLibraryMood() async {
        // Library Table: HSV 230,750,1000
        // Library:       HSV 47,370,1000
        let libTable = ids(for: "LIB_TABLE")
        let libMain  = ids(for: "LIBRARY_MAIN")
        await withTaskGroup(of: Void.self) { group in
            for did in libTable { group.addTask { await self.setColour(did, h: 230, s: 750, v: 1000) } }
            for did in libMain  { group.addTask { await self.setColour(did, h: 47,  s: 370, v: 1000) } }
        }
    }

    func runUpstairsMood() async {
        // Edison: HSV 238,597,1000
        for did in ids(for: "EDISON") {
            await setColour(did, h: 238, s: 597, v: 1000)
        }

        // Mark Ceiling (4 fixtures) with specific HSV per fixture ID
        let markIds = ids(for: "GROUP_MARK_CEILING")
        let perFixtureHSV: [String: (Int, Int, Int)] = [
            "eb769d0d341f66fd97ec6d": (241, 820, 350), // Mark Ceiling (desk/door)
            "ebbd0f17a205687e34jlso": (54,  630, 300), // Mark Ceiling (bed/window)
            "ebdaa37c3178e40fdfbzfe": (61,  630, 330), // Bed (bed/window)
            "eb87651f8a853730cdcthb": (227, 820, 350)  // Mark Ceiling (bed/door)
        ]
        await withTaskGroup(of: Void.self) { group in
            for did in markIds {
                if let (h, s, v) = perFixtureHSV[did] {
                    group.addTask { await self.setColour(did, h: h, s: s, v: v) }
                }
            }
        }
        // Per request: Ann Bedroom and Upstairs Bath unchanged (no-ops)
    }

    func runHallMood() async {
        // Hall Ceiling OFF
        await withTaskGroup(of: Void.self) { group in
            for did in ids(for: "HALL_CEILING") {
                group.addTask { await self.setOff(did) }
            }
        }
        // Hall Tall: HSV 43,571,1000
        // Strip Light: HSV 252,650,1000
        await withTaskGroup(of: Void.self) { group in
            for did in ids(for: "HALL_TALL") {
                group.addTask { await self.setColour(did, h: 43,  s: 571, v: 1000) }
            }
            for did in ids(for: "HALL_STRIP") {
                group.addTask { await self.setColour(did, h: 252, s: 650, v: 1000) }
            }
        }
    }
}

// MARK: - DarkToggleButtonStyle
struct DarkToggleButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        // We animate the visual changes when `active` toggles, and add a light spring scale.
        configuration.label
            .symbolVariant(active ? .fill : .none)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(active ? Color.yellow : Color.white)
            .font(.system(size: 16, weight: active ? .bold : .regular))
            .frame(width: 36, height: 36)
            .padding(8)
            .background(Color(.sRGB, red: 55/255, green: 65/255, blue: 81/255, opacity: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            // Pressed feedback
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            // Add a springy pop when the active state changes, similar to tab bar selection
            .animation(.interpolatingSpring(stiffness: 280, damping: 22), value: active)
            // Also animate color/weight transitions for a cohesive feel
            .animation(.easeInOut(duration: 0.18), value: configuration.isPressed)
            // Provide subtle haptic on state change (iOS 17+)
            .sensoryFeedback(.selection, trigger: active)
    }
}

// MARK: - UI
struct ContentView: View {
    @StateObject private var api = TuyaService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            NavigationStack {
                RoomView(room: .parlor)
                    .environmentObject(api)
                    .safeAreaInset(edge: .top) {
                        Color.clear.frame(height: 54)
                    }
            }
            .tabItem { Label("Parlor", systemImage: "sofa.fill") }

            NavigationStack {
                RoomView(room: .hall)
                    .environmentObject(api)
                    .safeAreaInset(edge: .top) {
                        Color.clear.frame(height: 54)
                    }
            }
            .tabItem { Label("Hall", systemImage: "door.left.hand.closed") }

            NavigationStack {
                RoomView(room: .library)
                    .environmentObject(api)
                    .safeAreaInset(edge: .top) {
                        Color.clear.frame(height: 54)
                    }
            }
            .tabItem { Label("Library", systemImage: "books.vertical.fill") }

            NavigationStack {
                RoomView(room: .upstairs)
                    .environmentObject(api)
                    .safeAreaInset(edge: .top) {
                        Color.clear.frame(height: 54)
                    }
            }
            .tabItem { Label("Upstairs", systemImage: "stairs") }
        }
        .foregroundStyle(AppTextColor)
        .background(Color(.sRGB, red: 28/255, green: 33/255, blue: 41/255, opacity: 0.12))
        .tint(AppTextColor)
        .buttonStyle(TapButtonStyle())
        .task {
            await api.refreshDevices()
            await NotificationScheduler.scheduleSunEvents()
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                Task { await api.refreshDevices() }
            }
        }
        .onOpenURL { url in handleDeepLink(url) }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "tuya" else { return }
        // Expect formats like: tuya://parlor/mood, tuya://parlor/off, tuya://parlor/high, tuya://parlor/medium, tuya://parlor/low
        let host = url.host?.lowercased()
        let components = url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
        guard let host, host == "parlor" else { return }
        let action = components.first ?? ""
        Task { await handleParlorAction(action) }
    }

    private func handleParlorAction(_ action: String) async {
        // Ensure devices list is ready
        if api.devices.isEmpty && !api.busy {
            await api.refreshDevices()
        }

        switch action {
        case "medium":
            // Custom Parlor Medium scene: per-fixture white values
            api.logAction(room: "Parlor", subject: "Control", setting: "MEDIUM", kelvin: nil)
            await api.runParlorMedium()
            return
        case "low":
            // Custom Parlor Low scene: ceiling OFF; specific per-fixture values
            api.logAction(room: "Parlor", subject: "Control", setting: "LOW", kelvin: nil)
            await api.runParlorLow()
            return
        case "high":
            let pct: Int = 100
            let settingName: String = action.uppercased()
            // Use a reasonable default white point for Parlor quick actions.
            let kelvin = 5816
            api.logAction(room: "Parlor", subject: "Control", setting: settingName, kelvin: kelvin)
            let groupIds = ["GROUP_PARLOR_CEILING", "GROUP_PARLOR_TALL", "READING_PLACEHOLDER", "TABLE_PLACEHOLDER"]
            for gid in groupIds {
                let ids = api.ids(for: gid)
                await withTaskGroup(of: Void.self) { group in
                    for did in ids {
                        group.addTask { await api.setWhite(did, kelvin: kelvin, brightnessPct: pct) }
                    }
                }
            }
            if let spotId = api.devices.first(where: { $0.name == "Parlor spot" })?.id {
                await api.setWhite(spotId, kelvin: 5200, brightnessPct: pct)
            }
            return
        case "mood":
            api.logAction(room: "Parlor", subject: "Control", setting: "Mood", kelvin: nil)
            await api.runParlorMood()
            return
        case "off":
            api.logAction(room: "Parlor", subject: "Control", setting: "Off", kelvin: nil)
            let groupIds = ["GROUP_PARLOR_CEILING", "GROUP_PARLOR_TALL", "READING_PLACEHOLDER", "TABLE_PLACEHOLDER"]
            await withTaskGroup(of: Void.self) { group in
                for gid in groupIds {
                    for did in api.ids(for: gid) {
                        group.addTask { await api.setOff(did) }
                    }
                }
            }
            return
        default:
            return
        }
    }
}

// MARK: - ColorEditorView
struct ColorEditorView: View {
    let device: TuyaDevice
    @Binding var hue: Double // 0-359
    @Binding var saturation: Double // 0-1000
    var onApply: (Double, Double) -> Void

    // Small, simple subview to help the type-checker
    private struct SwatchButton: View {
        let color: Color
        let isSelected: Bool
        let action: () -> Void
        var body: some View {
            Button(action: action) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(color)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
                    )
                    .frame(width: 40, height: 28)
            }
            .buttonStyle(.plain)
        }
    }

    private struct SwatchColumn: Identifiable {
        let id = UUID()
        let name: String
        let hue: Double
    }

    private let swatchColumns: [SwatchColumn] = [
        SwatchColumn(name: "Red", hue: 0),
        SwatchColumn(name: "Orange", hue: 30),
        SwatchColumn(name: "Yellow", hue: 60),
        SwatchColumn(name: "Chartreuse", hue: 90),
        SwatchColumn(name: "Green", hue: 120),
        SwatchColumn(name: "Turquoise", hue: 180),
        SwatchColumn(name: "Blue", hue: 240),
        SwatchColumn(name: "Violet", hue: 270)
    ]

    private let saturationSteps: [Double] = [350, 550, 750, 900, 1000]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Columnar swatch grid: 8 hue columns × 5 saturation rows
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(swatchColumns) { column in
                            VStack(spacing: 0) {
                                ForEach(Array(saturationSteps.enumerated()), id: \.offset) { idx, sat in
                                    let normalizedSaturation: Double = {
                                        let s = sat / 1000.0
                                        if s < 0 { return 0 }
                                        if s > 1 { return 1 }
                                        return s
                                    }()
                                    let hueFraction: Double = column.hue / 360.0
                                    let swatchColor = Color(hue: hueFraction, saturation: normalizedSaturation, brightness: 1.0)
                                    let selected: Bool = {
                                        let hSel = Int(hue) == Int(column.hue)
                                        let sSel = Int(saturation) == Int(sat)
                                        return hSel && sSel
                                    }()
                                    let percent: Int = {
                                        let step = Double(idx + 1)
                                        let total = Double(saturationSteps.count)
                                        return Int((step / total) * 100.0)
                                    }()

                                    SwatchButton(color: swatchColor, isSelected: selected) {
                                        let newHue = column.hue
                                        let newSat = sat
                                        hue = newHue
                                        saturation = newSat
                                        onApply(newHue, newSat)
                                    }
                                    .accessibilityLabel("Saturation \(percent)%")
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal)
                }

                // Live preview swatch
                let previewHue: Double = hue / 360.0
                let previewSat: Double = {
                    let s = saturation / 1000.0
                    if s < 0 { return 0 }
                    if s > 1 { return 1 }
                    return s
                }()
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hue: previewHue, saturation: previewSat, brightness: 1.0))
                    .frame(height: 60)
                    .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 8)
            .foregroundStyle(AppTextColor)
            .tint(AppTextColor)
            .background(Color(.sRGB, red: 36/255, green: 40/255, blue: 48/255, opacity: 1))
            .ignoresSafeArea()
            .navigationTitle(device.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .accessibilityLabel("Done")
                }
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
}

// MARK: - App entry
@main
struct TuyaScenesApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

