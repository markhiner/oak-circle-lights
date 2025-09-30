import WidgetKit
import SwiftUI
import AppIntents
import CryptoKit
import AVFoundation

struct ParlorEntry: TimelineEntry { 
    let date: Date
    let nextEventName: String
    let targetDate: Date?
}

struct ParlorIntentProvider: AppIntentTimelineProvider {
    typealias Intent = ParlorQuickControlIntent
    typealias Entry = ParlorEntry

    func placeholder(in context: Context) -> ParlorEntry { ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600)) }

    private struct SunriseSunsetResponse: Decodable {
        struct Results: Decodable { let sunrise: String; let sunset: String }
        let results: Results
        let status: String
    }
    
    private func fetchSunTimesAsync(lat: Double, lon: Double) async -> (Date?, Date?) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0")
        ]
        guard let url = components.url else { return (nil, nil) }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return (nil, nil) }
            let decoded = try JSONDecoder().decode(SunriseSunsetResponse.self, from: data)
            guard decoded.status == "OK" else { return (nil, nil) }
            let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            func parseISO(_ s: String) -> Date? {
                if let d = iso.date(from: s) { return d }
                let fallback = ISO8601DateFormatter(); fallback.formatOptions = [.withInternetDateTime]
                return fallback.date(from: s)
            }
            let sunrise = parseISO(decoded.results.sunrise)
            let sunset  = parseISO(decoded.results.sunset)
            return (sunrise, sunset)
        } catch {
            return (nil, nil)
        }
    }

    private func computeNextEventAsync(now: Date = Date()) async -> (String, Date?) {
        let latitude: Double = 36.6854
        let longitude: Double = -78.8976
        let (sunriseUTC, sunsetUTC) = await fetchSunTimesAsync(lat: latitude, lon: longitude)
        if let sunriseUTC, let sunsetUTC {
            let sunrise = sunriseUTC
            let sunset  = sunsetUTC
            if now < sunrise { return ("Sunrise", sunrise) }
            if now < sunset  { return ("Sunset", sunset) }
            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: sunrise) { return ("Sunrise", tomorrow) }
            return ("Sunrise", nil)
        }
        // Fallback: next top-of-hour to ensure countdown visibility
        let cal = Calendar.current
        let nextHour = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        return ("Sunset", nextHour)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> Entry {
        var (label, nextDate) = await computeNextEventAsync()
        // Ensure countdown always has a target in snapshot
        if nextDate == nil {
            let cal = Calendar.current
            let now = Date()
            let fallback = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
            nextDate = fallback
            label = "Sunset"
        }
        return ParlorEntry(date: .now, nextEventName: label, targetDate: nextDate)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<Entry> {
        var (label, nextDate) = await computeNextEventAsync()
        // Fallback: if we couldn't compute a target, use the next top-of-hour so the countdown appears
        if nextDate == nil {
            let cal = Calendar.current
            let now = Date()
            let fallback = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
            nextDate = fallback
            label = "Sunset"
        }
        let entry = ParlorEntry(date: .now, nextEventName: label, targetDate: nextDate)
        let policy: TimelineReloadPolicy = .after((nextDate ?? Date().addingTimeInterval(3600)).addingTimeInterval(5))
        return Timeline(entries: [entry], policy: policy)
    }

    // MARK: - Sunrise/Sunset helpers (simple network-based calculation)
    private func fetchSunTimes(lat: Double, lon: Double) -> (Date?, Date?) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0")
        ]
        guard let url = components.url else { return (nil, nil) }

        var sunrise: Date? = nil
        var sunset: Date? = nil
        let semaphore = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: url) { data, response, _ in
            defer { semaphore.signal() }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data else { return }
            if let decoded = try? JSONDecoder().decode(SunriseSunsetResponse.self, from: data), decoded.status == "OK" {
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                func parseISO(_ s: String) -> Date? {
                    if let d = iso.date(from: s) { return d }
                    let fallback = ISO8601DateFormatter(); fallback.formatOptions = [.withInternetDateTime]
                    return fallback.date(from: s)
                }
                sunrise = parseISO(decoded.results.sunrise)
                sunset  = parseISO(decoded.results.sunset)
            }
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 4)
        return (sunrise, sunset)
    }

    private func computeNextEvent(now: Date = Date()) -> (String, Date?) {
        let latitude: Double = 36.6854
        let longitude: Double = -78.8976
        let (sunriseUTC, sunsetUTC) = fetchSunTimes(lat: latitude, lon: longitude)
        guard let sunriseUTC, let sunsetUTC else { return ("Sunrise", nil) }
        let sunrise = sunriseUTC
        let sunset  = sunsetUTC
        if now < sunrise { return ("Sunrise", sunrise) }
        if now < sunset  { return ("Sunset", sunset) }
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: sunrise) { return ("Sunrise", tomorrow) }
        return ("Sunrise", nil)
    }
}

// MARK: - AppIntent for background actions
enum ParlorQuickAction: String, AppEnum, CaseDisplayRepresentable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Parlor Action"
    static var caseDisplayRepresentations: [ParlorQuickAction: DisplayRepresentation] = [
        .high: "High", .medium: "Medium", .low: "Low", .mood: "Mood", .off: "Off"
    ]
    case high, medium, low, mood, off
}

struct ParlorQuickControlIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Parlor Control"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Action")
    var action: ParlorQuickAction?

    init() {}
    init(action: ParlorQuickAction?) { self.action = action }

    func perform() async throws -> some IntentResult {
        let controller = ParlorController()
        await controller.run(action ?? .medium)
        if let next = await SunEventService.nextEvent() {
            switch next {
            case "Sunrise":
                WidgetSoundPlayer.shared.play("morning.wav")
            case "Sunset":
                WidgetSoundPlayer.shared.play("evening.wav")
            default:
                break
            }
        }
        // AppIntents doesn't support returning a deep link via `.result(opening:)`.
        // The app will open because `openAppWhenRun` is true.
        return .result()
    }
}

struct ParlorRunActionIntent: AppIntent {
    static var title: LocalizedStringResource = "Run Parlor Action"
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Action")
    var action: ParlorQuickAction

    init() {}
    init(action: ParlorQuickAction) { self.action = action }

    func perform() async throws -> some IntentResult {
        let controller = ParlorController()
        await controller.run(action)
        if let next = await SunEventService.nextEvent() {
            switch next {
            case "Sunrise":
                WidgetSoundPlayer.shared.play("morning.wav")
            case "Sunset":
                WidgetSoundPlayer.shared.play("evening.wav")
            default:
                break
            }
        }
        // Deep linking via `.result(opening:)` is not supported; rely on `openAppWhenRun` to foreground the app.
        return .result()
    }
}

// MARK: - Sound and Sun Event Helpers
final class WidgetSoundPlayer {
    static let shared = WidgetSoundPlayer()
    private var player: AVAudioPlayer?
    func play(_ filename: String) {
        guard let url = Bundle.main.url(forResource: filename, withExtension: nil) else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
            try AVAudioSession.sharedInstance().setActive(true, options: [])
            player = try AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
            player?.play()
        } catch {
            // ignore audio errors in widget/intent context
        }
    }
}

private struct SunEventService {
    private struct Response: Decodable {
        struct Results: Decodable { let sunrise: String; let sunset: String }
        let results: Results
        let status: String
    }
    static func nextEvent(now: Date = Date()) async -> String? {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(36.6854)),
            URLQueryItem(name: "lng", value: String(-78.8976)),
            URLQueryItem(name: "formatted", value: "0")
        ]
        guard let url = components.url else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            guard decoded.status == "OK" else { return nil }
            let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            func parseISO(_ s: String) -> Date? {
                if let d = iso.date(from: s) { return d }
                let fallback = ISO8601DateFormatter(); fallback.formatOptions = [.withInternetDateTime]
                return fallback.date(from: s)
            }
            guard let sunrise = parseISO(decoded.results.sunrise), let sunset = parseISO(decoded.results.sunset) else { return nil }
            if now < sunrise { return "Sunrise" }
            if now < sunset  { return "Sunset" }
            return "Sunrise" // next day's sunrise
        } catch {
            return nil
        }
    }
}

// MARK: - Minimal controller to execute Tuya actions from the widget
final class ParlorController {
    // MARK: Secrets (from extension Info.plist)
    private struct AppSecrets {
        static let accessId  = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ACCESS_ID") as? String) ?? ""
        static let accessKey = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ACCESS_KEY") as? String) ?? ""
        static let endpoint  = (Bundle.main.object(forInfoDictionaryKey: "TUYA_ENDPOINT") as? String) ?? "https://openapi.tuyaus.com"
        static let uid       = (Bundle.main.object(forInfoDictionaryKey: "TUYA_UID") as? String) ?? ""
    }

    // If secrets are missing, we no-op to avoid launching the app
    private var canRun: Bool { !AppSecrets.accessId.isEmpty && !AppSecrets.accessKey.isEmpty && !AppSecrets.uid.isEmpty }

    // MARK: - Networking (minimal Tuya v2)
    private var accessToken: String?

    private func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format:"%02x", $0) }.joined()
    }
    private func hmacSHA256Hex(key: String, message: String) -> String {
        let k = SymmetricKey(data: Data(key.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: k)
        return mac.map { String(format:"%02x", $0) }.joined().uppercased()
    }
    private func stringToSign(method: String, pathWithQuery: String, body: Data?) -> String {
        "\(method.uppercased())\n\(sha256Hex(body ?? Data()))\n\n\(pathWithQuery)"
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
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = method
        r.httpBody = body
        headers(method: method, path: path, body: body).forEach { r.addValue($1, forHTTPHeaderField: $0) }
        let (data, resp) = try await URLSession.shared.data(for: r)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "TuyaHTTP", code: status, userInfo: nil)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct TokenResp: Decodable { let success: Bool; let result: TokenResult?; let msg: String? }
    private struct TokenResult: Decodable { let access_token: String }

    @discardableResult
    private func ensureToken() async throws -> String {
        if let tok = accessToken { return tok }
        let resp = try await request("GET", "/v1.0/token?grant_type=1", as: TokenResp.self)
        guard resp.success, let tok = resp.result?.access_token else {
            throw URLError(.userAuthenticationRequired)
        }
        accessToken = tok
        return tok
    }

    private func postCommands(_ deviceId: String, commands: [[String: Any]]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["commands": commands], options: [])
        struct CmdResp: Decodable { let success: Bool }
        try await ensureToken()
        let resp = try await request("POST", "/v1.0/devices/\(deviceId)/commands", body: body, as: CmdResp.self)
        guard resp.success else { throw URLError(.cannotWriteToFile) }
    }

    private func kelvinToTempValue(_ k: Int) -> Int {
        let KMIN = 2700, KMAX = 6500
        let clamped = max(KMIN, min(KMAX, k))
        return Int(round(Double(clamped - KMIN) / Double(KMAX - KMIN) * 1000.0))
    }
    private func pctTo1000(_ p: Int) -> Int { max(0, min(1000, Int(round(Double(p) * 10.0)))) }

    private func setWhite(_ deviceId: String, kelvin: Int, brightnessPct: Int) async {
        do {
            try await postCommands(deviceId, commands: [
                ["code": "switch_led", "value": true],
                ["code": "work_mode",  "value": "white"],
                ["code": "bright_value_v2", "value": pctTo1000(brightnessPct)],
                ["code": "temp_value_v2",   "value": kelvinToTempValue(kelvin)]
            ])
        } catch {
            // best-effort; ignore errors in widget context
        }
    }
    private func setColour(_ deviceId: String, h: Int, s: Int, v: Int) async {
        let hsvObj: [String: Any] = ["h": (h % 360), "s": s, "v": v]
        let hsvStr = String(data: try! JSONSerialization.data(withJSONObject: hsvObj), encoding: .utf8)!
        do {
            try await postCommands(deviceId, commands: [
                ["code": "switch_led", "value": true],
                ["code": "work_mode",  "value": "colour"],
                ["code": "colour_data_v2", "value": hsvStr]
            ])
        } catch {
            // ignore
        }
    }
    private func setOff(_ deviceId: String) async {
        do { try await postCommands(deviceId, commands: [["code": "switch_led", "value": false]]) } catch {}
    }

    // MARK: - Parlor IDs and helpers
    private let parlorIDs: [String: String] = [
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

    private func ids(for groupedId: String) -> [String] {
        switch groupedId {
        case "GROUP_PARLOR_CEILING":
            return ["Parlor Ceiling 1","Parlor Ceiling 2","Parlor Ceiling 3","Parlor Ceiling 4","Parlor Ceiling 5"].compactMap { parlorIDs[$0] }
        case "GROUP_PARLOR_TALL":
            return ["Parlor Tall","Parlor Tall 2"].compactMap { parlorIDs[$0] }
        case "READING_PLACEHOLDER":
            return parlorIDs["Parlor Reading"].map { [$0] } ?? []
        case "TABLE_PLACEHOLDER":
            return parlorIDs["Parlor Table"].map { [$0] } ?? []
        default:
            return [groupedId]
        }
    }

    // MARK: - Scenes
    func run(_ action: ParlorQuickAction) async {
        guard canRun else { return }
        switch action {
        case .off:
            let groups = ["GROUP_PARLOR_CEILING", "GROUP_PARLOR_TALL", "READING_PLACEHOLDER", "TABLE_PLACEHOLDER"]
            await withTaskGroup(of: Void.self) { group in
                for gid in groups { for did in ids(for: gid) { group.addTask { await self.setOff(did) } } }
            }
        case .high:
            let kelvin = 5816
            let pct = 100
            let groups = ["GROUP_PARLOR_CEILING", "GROUP_PARLOR_TALL", "READING_PLACEHOLDER", "TABLE_PLACEHOLDER"]
            for gid in groups {
                await withTaskGroup(of: Void.self) { group in
                    for did in ids(for: gid) { group.addTask { await self.setWhite(did, kelvin: kelvin, brightnessPct: pct) } }
                }
            }
            // Override spot to 5200K @ 100% regardless of time of day
            if let did = parlorIDs["Parlor spot"] {
                await self.setWhite(did, kelvin: 5200, brightnessPct: 100)
            }
        case .medium:
            await runParlorMedium()
        case .low:
            await runParlorLow()
        case .mood:
            await runParlorMood()
        }
    }

    private func runParlorLow() async {
        // Ceilings OFF
        for did in ids(for: "GROUP_PARLOR_CEILING") { await setOff(did) }
        await withTaskGroup(of: Void.self) { group in
            if let did = parlorIDs["Parlor spot"] { group.addTask { await self.setColour(did, h: 118, s: 610, v: 1000) } }
            if let did = parlorIDs["Parlor Tall"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 5) } } // White: 3000K @ 5%
            if let did = parlorIDs["Parlor Tall 2"] { group.addTask { await self.setWhite(did, kelvin: 4379, brightnessPct: 5) } } // White: 4379K @ 5%
            if let did = parlorIDs["Parlor Table"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 15) } } // White: 3000K @ 15%
            if let did = parlorIDs["Parlor Reading"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 15) } } // White: 3000K @ 15%
        }
    }

    private func runParlorMedium() async {
        await withTaskGroup(of: Void.self) { group in
            if let did = parlorIDs["Parlor Tall"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 20) } }   // White: 3000K @ 20%
            if let did = parlorIDs["Parlor Tall 2"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 20) } } // White: 3000K @ 20%
            if let did = parlorIDs["Parlor Ceiling 2"] { group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) } } // White: 3517K @ 20%
            if let did = parlorIDs["Parlor Ceiling 3"] { group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) } } // White: 3517K @ 20%
            if let did = parlorIDs["Parlor Ceiling 4"] { group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) } } // White: 3517K @ 20%
            if let did = parlorIDs["Parlor Ceiling 5"] { group.addTask { await self.setWhite(did, kelvin: 3517, brightnessPct: 20) } } // White: 3517K @ 20%
            if let did = parlorIDs["Parlor spot"] { group.addTask { await self.setWhite(did, kelvin: 4083, brightnessPct: 50) } }       // White: 4083K @ 50%
            if let did = parlorIDs["Parlor Table"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 35) } }      // White: 3000K @ 35%
            if let did = parlorIDs["Parlor Reading"] { group.addTask { await self.setWhite(did, kelvin: 3000, brightnessPct: 35) } }    // White: 3000K @ 35%
        }
    }

    private func runParlorMood() async {
        await withTaskGroup(of: Void.self) { group in
            if let did = parlorIDs["Parlor spot"] { group.addTask { await self.setColour(did, h: 245, s: 400, v: 1000) } }
            if let did = parlorIDs["Parlor Tall"] { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = parlorIDs["Parlor Ceiling 2"] { group.addTask { await self.setColour(did, h: 241, s: 500, v: 1000) } }
            if let did = parlorIDs["Parlor Ceiling 4"] { group.addTask { await self.setColour(did, h: 241, s: 500, v: 1000) } }
            if let did = parlorIDs["Parlor Tall 2"] { group.addTask { await self.setColour(did, h: 40,  s: 550, v: 550) } }
            if let did = parlorIDs["Parlor Ceiling 3"] { group.addTask { await self.setColour(did, h: 36,  s: 350, v: 350) } }
            if let did = parlorIDs["Parlor Ceiling 5"] { group.addTask { await self.setColour(did, h: 248, s: 500, v: 1000) } }
            if let did = parlorIDs["Parlor Reading"] { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = parlorIDs["Parlor Table"] { group.addTask { await self.setColour(did, h: 32,  s: 550, v: 550) } }
            if let did = parlorIDs["Parlor Ceiling 1"] { group.addTask { await self.setWhite(did, kelvin: 5816, brightnessPct: 50) } }
        }
    }
}

struct Action: Identifiable { 
    let id = UUID(); 
    let title: String; 
    let systemName: String; 
    let path: String 
}

struct ParlorControlsView: View {
    let entry: ParlorEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.calendar) private var calendar

    private let actions: [Action] = [
        Action(title: "Hi",   systemName: "lightbulb.max", path: "high"),
        Action(title: "Med",  systemName: "lightbulb.min", path: "medium"),
        Action(title: "Lo",   systemName: "lightbulb", path: "low"),
        Action(title: "Mood", systemName: "face.smiling", path: "mood"),
        Action(title: "Off",  systemName: "lightbulb.slash", path: "off")
    ]

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                VStack(spacing: 8) {
                    countdownView()
                    VStack(spacing: 8) {
                        HStack(spacing: 8) { control(actions[0]); control(actions[1]) }
                        HStack(spacing: 8) { control(actions[2]); control(actions[3]) }
                        HStack(spacing: 8) { control(actions[4]) }
                    }
                }
                .padding(8)
            default:
                VStack(alignment: .leading, spacing: 10) {
                    countdownView()
                    HStack(spacing: 8) {
                        ForEach(actions) { action in control(action) }
                    }
                }
                .padding(12)
            }
        }
        .containerBackground(for: .widget) {
            Color(.sRGB, red: 28/255, green: 33/255, blue: 41/255, opacity: 1)
        }
    }

    @ViewBuilder
    private func countdownView() -> some View {
        VStack {
            Text("Parlor")
                .font(.custom("Heavitas", size: 14))
                .foregroundStyle(.white.opacity(0.9))

            // Always compute a fallback target so the countdown shows even if targetDate is nil
            let cal = Calendar.current
            let now = Date()
            let target = entry.targetDate ?? (cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600))

            let remaining = max(0, target.timeIntervalSinceNow)
            let finalTen: TimeInterval = 10 * 60
            let finalHour: TimeInterval = 60 * 60

            let baseColor: Color = remaining <= finalTen ? .orange : (remaining <= finalHour ? .red : .clear)
            let textColor: Color = remaining <= finalTen ? .red : .white
            let tint = baseColor.opacity(remaining <= finalTen ? 0.6 : (remaining <= finalHour ? 0.35 : 0.0))

            let row = HStack(spacing: 6) {
                Image(systemName: entry.nextEventName == "Sunrise" ? "sunrise.fill" : "sunset.fill")
                    .foregroundStyle(.white.opacity(0.9))
                Text(timerInterval: Date.now...target, countsDown: true)
                    .monospacedDigit()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(textColor)
            }
            .padding(8)

            if #available(iOS 18.0, *) {
                row
                    .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: 10))
            } else {
                row
                    .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
            }
        }
    }

    @ViewBuilder
    private func control(_ action: Action) -> some View {
        let intentAction: ParlorQuickAction = {
            switch action.path {
            case "high": return .high
            case "medium": return .medium
            case "low": return .low
            case "mood": return .mood
            case "off": return .off
            default: return .medium
            }
        }()

        if #available(iOS 17.0, *) {
            Button(intent: ParlorRunActionIntent(action: intentAction)) {
                VStack(spacing: 4) {
                    Image(systemName: action.systemName)
                        .symbolVariant(.fill)
                        .foregroundStyle(action.path == "off" ? .red : .yellow)
                        .frame(width: 26, height: 22)
                    if family != .systemSmall {
                        Text(action.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            // Fallback for older OS versions: deep link will open the app
            let url = URL(string: "tuya://parlor/\(action.path)")!
            Link(destination: url) {
                VStack(spacing: 4) {
                    Image(systemName: action.systemName)
                        .symbolVariant(.fill)
                        .foregroundStyle(action.path == "off" ? .red : .yellow)
                        .frame(width: 26, height: 22)
                    if family != .systemSmall {
                        Text(action.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

struct ParlorControlsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ParlorControlsWidget", intent: ParlorQuickControlIntent.self, provider: ParlorIntentProvider()) { entry in
            ParlorControlsView(entry: entry)
                .widgetURL(URL(string: "tuya://parlor")) // tapping outside buttons opens app
        }
        .configurationDisplayName("Parlor Controls")
        .description("Quick parlor lighting controls")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview(as: .systemSmall) {
    ParlorControlsWidget()
} timeline: {
    ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600))
}

#Preview(as: .systemMedium) {
    ParlorControlsWidget()
} timeline: {
    ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600))
}

