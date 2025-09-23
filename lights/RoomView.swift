import SwiftUI

struct RoomView: View {
    let room: Room
    @EnvironmentObject var api: TuyaService
    
    @State private var lights: [RoomLight]
    @State private var activeScene: String?
    @State private var sunrise: Date = Date.now.addingTimeInterval(-3600 * 6)
    @State private var sunset: Date = Date.now.addingTimeInterval(3600 * 6)
    @State private var isNight: Bool = false
    @AppStorage("isNightCached") private var isNightCached: Bool = false
    
    @State private var selectedLightForColor: RoomLight? = nil
    @State private var showingLogSheet: Bool = false
    
    private let latitude: Double = 36.6854
    private let longitude: Double = -78.8976
    
    init(room: Room) {
        self.room = room
        _lights = State(initialValue: RoomInventory.lights(for: room))
    }
    
    var body: some View {
        VStack(spacing: 12) {
            headerView
            
            sceneControls
            
            lightsPanel
            
            Spacer()
        }
        .padding(.top, 90)
        .foregroundStyle(.white)
        .background(
            Group {
                if isNightCached {
                    Image("night_bg")
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                } else {
                    Image("day_bg")
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                }
            }
        )
#if os(visionOS)
        .glassBackgroundEffect()
#endif
        .sheet(item: $selectedLightForColor) { selected in
            ColorEditorSheet(light: selected) { hue, sat in
                Task { await applyColor(h: Int(hue), s: Int(sat)) }
            }
            .presentationDetents([.medium])
            .presentationBackground(.thinMaterial)
        }
        .sheet(isPresented: $showingLogSheet) {
            LogSheetView()
                .environmentObject(api)
                .presentationDetents([.medium, .large])
                .presentationBackground(.thinMaterial)
        }
        .task { await fetchSunTimesAndUpdateBackground() }
        .onAppear {
            self.isNight = self.isNightCached
            Task {
                // Map visible lights to real device IDs (expand groups)
                let ids = lights.flatMap { api.ids(for: $0.id) }
                let states = await api.fetchInitialOnStates(for: ids)
                // For a group, consider it on if any member is on
                await MainActor.run {
                    for idx in lights.indices {
                        let light = lights[idx]
                        if light.isGroup {
                            let memberIds = api.ids(for: light.id)
                            let anyOn = memberIds.contains(where: { states[$0] == true })
                            lights[idx].isOn = anyOn
                        } else {
                            lights[idx].isOn = states[light.id] ?? false
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private var headerView: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(room.displayName)
                .font(.custom("Heavitas", size: 30))
                .foregroundColor(.accentYellow)
                .shadow(radius: 8)

            Spacer(minLength: 8)

            // Refresh button (circular glass)
            Button {
                Task { await api.refreshDevices() }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.clear)
                        .glassEffect(.regular.tint(.white.opacity(0.10)).interactive(), in: .circle)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    if api.busy {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.white)
                            .font(.system(size: 18, weight: .semibold))
                    }
                }
                .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh Devices")

            // Log button (circular glass)
            Button {
                showingLogSheet = true
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.clear)
                        .glassEffect(.regular.tint(.white.opacity(0.10)).interactive(), in: .circle)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    Image(systemName: "text.justify")
                        .foregroundStyle(.white)
                        .font(.system(size: 18, weight: .semibold))
                }
                .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Log")
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
    
    @ViewBuilder
    private var sceneControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                // Background container with subtle stroke, shadow, and restored glass effect
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.clear)
                    .glassEffect()
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 4)

                // Active pill highlight inside the container
                HStack(spacing: 12) {
                    // Invisible layout to compute positions
                    ForEach(["max","min","mid","mood","off"], id: \.self) { id in
                        Color.clear
                            .frame(width: 64, height: 64)
                            .overlay(
                                Group {
                                    if activeScene == id {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.4))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 2)
                                            )
                                            .transition(.opacity)
                                    }
                                }
                            )
                    }
                }
                .padding(.horizontal, 12)

                // Actual row of buttons
                HStack(spacing: 12) {
                    labeledSceneButton(title: "High", systemName: "lightbulb.max", sceneID: "max")
                    labeledSceneButton(title: "Medium", systemName: "lightbulb.min", sceneID: "min")
                    labeledSceneButton(title: "Low", systemName: "lightbulb", sceneID: "mid")
                    labeledSceneButton(title: "Mood", systemName: "face.smiling", sceneID: "mood")
                    labeledSceneButton(title: "Off", systemName: "lightbulb.slash", sceneID: "off")
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 76)
            .padding(.horizontal)
        }
    }
    
    @ViewBuilder
    private var lightsPanel: some View {
        ZStack {
            // Liquid Glass panel background
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.clear)
                .glassEffect(.regular.tint(.white.opacity(0.08)).interactive(), in: .rect(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.10), radius: 12, x: 0, y: 8)

            VStack(alignment: .leading, spacing: 8) {
                // Removed "Lights" header as per instructions
                ForEach($lights) { $light in
                    lightRow($light)
                        .padding(.vertical, 4)
                }
                .padding(.horizontal)
            }
            .padding(12)
        }
        .padding(.horizontal)
    }
    
    @ViewBuilder
    private func lightRow(_ light: Binding<RoomLight>) -> some View {
        VStack(alignment: .leading) {
            HStack(spacing: 10) {
                // On/Off toggle next to the name
                Button {
                    light.isOn.wrappedValue.toggle()
                    Task {
                        if light.isOn.wrappedValue {
                            let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunrise: sunrise, sunset: sunset)
                            let ids = api.ids(for: light.wrappedValue.id)
                            for id in ids { await api.setWhite(id, kelvin: kelvin, brightnessPct: brightnessPct(light.brightness.wrappedValue)) }
                        } else {
                            let ids = api.ids(for: light.wrappedValue.id)
                            for id in ids { await api.setOff(id) }
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.clear)
                            .glassEffect(.regular.tint(light.isOn.wrappedValue ? .accentColor.opacity(0.9) : .white.opacity(0.10)).interactive(), in: .circle)
                            .overlay(
                                Circle().strokeBorder(light.isOn.wrappedValue ? Color.yellow.opacity(0.55) : Color.white.opacity(0.14), lineWidth: light.isOn.wrappedValue ? 1.5 : 1)
                            )
                        Image(systemName: light.isOn.wrappedValue ? "lightbulb.max.fill" : "lightbulb")
                            .foregroundStyle(light.isOn.wrappedValue ? .accentYellow : .white)
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)

                Text(displayName(for: light.wrappedValue))
                    .font(.subheadline)

                Spacer(minLength: 8)

                // Color button same size/style as toggle
                Button {
                    selectedLightForColor = light.wrappedValue
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.clear)
                            .glassEffect(.regular.tint(.white.opacity(0.10)).interactive(), in: .circle)
                            .overlay(
                                Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                            )
                        Image(systemName: "paintpalette")
                            .foregroundStyle(.white)
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
            }
            
            Slider(value: Binding(
                get: { Double(light.brightness.wrappedValue) },
                set: { newVal in
                    light.brightness.wrappedValue = Int(newVal)
                    if light.isOn.wrappedValue {
                        Task {
                            let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunrise: sunrise, sunset: sunset)
                            let ids = api.ids(for: light.wrappedValue.id)
                            for id in ids {
                                await api.setWhite(id, kelvin: kelvin, brightnessPct: brightnessPct(light.brightness.wrappedValue))
                            }
                        }
                    }
                }
            ), in: 0...1000)
        }
    }
    
    @ViewBuilder
    private func labeledSceneButton(title: String, systemName: String, sceneID: String) -> some View {
        Button {
            activeScene = sceneID
            Task { await applyScene(sceneID) }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemName)
                    .symbolVariant(.fill)
                    .foregroundStyle(activeScene == sceneID ? .yellow : .white)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 52, height: 42)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(y: -7)
            }
            .frame(width: 64, height: 64)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(activeScene == sceneID ? 0.24 : 0.12), lineWidth: activeScene == sceneID ? 2 : 1.5)
            )
        }
        .buttonStyle(.plain)
    }
    
    func applyScene(_ preset: String) async {
        if room == .parlor, ["max","min","mid","off","mood"].contains(preset) {
            await api.runParlorPreset(preset)
            return
        }
        for light in lights {
            await api.applyPreset(groupOrDeviceId: light.id, preset: preset)
        }
    }
    
    func applyColor(h: Int, s: Int) async {
        guard let id = selectedLightForColor?.id else { return }
        let ids = api.ids(for: id)
        await withTaskGroup(of: Void.self) { group in
            for did in ids { group.addTask { await api.setColour(did, h: h, s: s, v: 1000) } }
        }
    }
    
    func isGroup(_ id: String) -> Bool {
        id.hasPrefix("GROUP_")
    }
    
    func brightnessPct(_ v: Int) -> Int {
        let pct = Int((Double(v) / 10.0).rounded())
        return max(0, min(100, pct))
    }
    
    func displayName(for light: RoomLight) -> String {
        var name = light.name
        let isParlor = room.displayName.lowercased().contains("parlor")
        if isParlor {
            // Normalize by stripping the room prefix and trimming
            var base = name.replacingOccurrences(of: "parlor", with: "", options: [.caseInsensitive], range: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            base = base.replacingOccurrences(of: "  ", with: " ")

            // Map specific fixtures
            let lower = base.lowercased()
            if lower == "tall" || lower == "floorlamp" || lower == "floor lamp" || lower == "parlor tall" {
                return "Floor Lamp"
            }
            if lower == "table" || lower == "table lamp" || lower == "parlor table" {
                return "Table Lamp"
            }
            if lower == "reading" || lower == "reading lamp" || lower == "parlor reading" {
                return "Reading Lamp"
            }

            // Default to capitalized cleaned name
            return base.capitalized
        }
        return name
    }
    
    func fetchSunTimesAndUpdateBackground() async {
        do {
            let (sunrise, sunset) = try await fetchSunTimes(lat: latitude, lon: longitude)
            await MainActor.run {
                self.sunrise = sunrise
                self.sunset = sunset
                let now = Date()
                self.isNight = (now < sunrise) || (now >= sunset)
                self.isNightCached = self.isNight
                #if DEBUG
                print("[SunriseAPI] Night check — beforeSunrise: \(now < sunrise), afterSunset: \(now >= sunset), isNight: \(self.isNight)")
                print("[SunriseAPI] Now local: \(DateFormatter.localizedString(from: now, dateStyle: .medium, timeStyle: .medium))")
                print("[SunriseAPI] Using sunrise local: \(DateFormatter.localizedString(from: self.sunrise, dateStyle: .medium, timeStyle: .medium))")
                print("[SunriseAPI] Using sunset  local: \(DateFormatter.localizedString(from: self.sunset, dateStyle: .medium, timeStyle: .medium))")
                print("[SunriseAPI] isNight = \(self.isNight) -> background = \(self.isNight ? "night_bg" : "day_bg")")
                #endif
            }
        } catch {
            // Keep existing defaults if the network call fails
            await MainActor.run {
                self.isNight = Date() >= self.sunset
                self.isNightCached = self.isNight
                #if DEBUG
                let df = DateFormatter()
                df.dateStyle = .medium
                df.timeStyle = .medium
                df.timeZone = .current
                print("[SunriseAPI] Fetch failed: \(error). Falling back to existing sunset: \(df.string(from: self.sunset)). isNight = \(Date() >= self.sunset)")
                #endif
            }
            #if DEBUG
            print("Failed to fetch sun times: \(error)")
            #endif
        }
    }
    
    struct SunriseSunsetResponse: Decodable {
        struct Results: Decodable {
            let sunrise: String
            let sunset: String
        }
        let results: Results
        let status: String
    }

    func fetchSunTimes(lat: Double, lon: Double) async throws -> (Date, Date) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0") // ISO8601 UTC
        ]
        #if DEBUG
        print("[SunriseAPI] Request URL: \(components.url?.absoluteString ?? "<nil>")")
        #endif
        
        let url = components.url!
        let (data, response) = try await URLSession.shared.data(from: url)
        
        #if DEBUG
        if let http = response as? HTTPURLResponse {
            let preview = String(data: data.prefix(512), encoding: .utf8) ?? "<non-utf8>"
            print("[SunriseAPI] Status: \(http.statusCode)\n[SunriseAPI] Body preview: \(preview)")
        }
        #endif
        
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(SunriseSunsetResponse.self, from: data)
        #if DEBUG
        print("[SunriseAPI] Decoded sunrise: \(decoded.results.sunrise), sunset: \(decoded.results.sunset), status: \(decoded.status)")
        #endif
        
        guard decoded.status == "OK" else {
            throw URLError(.cannotParseResponse)
        }

        // Parse ISO8601 times (UTC)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        // Some responses may omit fractional seconds; attempt fallback parser
        func parseISO(_ s: String) -> Date? {
            if let d = iso.date(from: s) { return d }
            let fallback = ISO8601DateFormatter()
            fallback.formatOptions = [.withInternetDateTime]
            return fallback.date(from: s)
        }

        guard let sunrise = parseISO(decoded.results.sunrise),
              let sunset = parseISO(decoded.results.sunset) else {
            throw URLError(.cannotParseResponse)
        }
        
        #if DEBUG
        let utcFormatter = ISO8601DateFormatter()
        utcFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        let localFormatter = DateFormatter()
        localFormatter.dateStyle = .medium
        localFormatter.timeStyle = .medium
        localFormatter.timeZone = .current
        print("[SunriseAPI] Parsed sunrise UTC: \(utcFormatter.string(from: sunrise))")
        print("[SunriseAPI] Parsed sunset  UTC: \(utcFormatter.string(from: sunset))")
        print("[SunriseAPI] Parsed sunrise local: \(localFormatter.string(from: sunrise))")
        print("[SunriseAPI] Parsed sunset  local: \(localFormatter.string(from: sunset))")
        #endif

        return (sunrise, sunset)
    }
}

struct ColorEditorSheet: View {
    let light: RoomLight
    var onApply: (Double, Double) -> Void
    @State private var hue: Double = 0
    @State private var saturation: Double = 600

    var body: some View {
        RoomColorEditorView(device: TuyaDevice(id: light.id, name: light.name, category: "dj", online: true), hue: $hue, saturation: $saturation) { h, s in
            onApply(h, s)
        }
        .background(.ultraThinMaterial)
    }
}

struct RoomColorEditorView: View {
    let device: TuyaDevice
    @Binding var hue: Double
    @Binding var saturation: Double
    var onApply: (Double, Double) -> Void
    
    private let hueRows: [Int] = [0, 30, 60, 90, 120, 180, 240, 270, 300] // red, orange, yellow, chartreuse, green, cyan, blue, purple, magenta
    private let saturationSteps = Array(stride(from: 1000, through: 200, by: -200))
    
    var body: some View {
        VStack {
            ForEach(hueRows, id: \.self) { h in
                HStack(spacing: 6) {
                    ForEach(saturationSteps, id: \.self) { s in
                        SwatchButton(hue: Double(h), saturation: Double(s), isSelected: isSelected(h: Double(h), s: Double(s))) {
                            hue = Double(h)
                            saturation = Double(s)
                            onApply(hue, saturation)
                        }
                    }
                }
            }
        }
        // Adjust vertical spacing between rows of swatches
        .padding()
    }
    
    private func isSelected(h: Double, s: Double) -> Bool {
        Int(hue) == Int(h) && Int(saturation) == Int(s)
    }
    
    private struct SwatchButton: View {
        let hue: Double
        let saturation: Double
        let isSelected: Bool
        let action: () -> Void
        
        var body: some View {
            Button(action: action) {
                RoundedRectangle(cornerRadius: 8, style: .continuous) // changed from 6 to 8
                    .fill(Color(hue: hue / 360.0, saturation: saturation / 1000.0, brightness: 1))
                    .frame(width: 40, height: 44) // changed height from 28 to 44
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous) // changed from 6 to 8
                            .stroke(isSelected ? Color.white : Color.clear, lineWidth: isSelected ? 2 : 0)
                    )
            }
            .buttonStyle(.plain)
        }
    }
}

// GlassEffect: lightweight fallback implementation for legibility
public struct GlassStyle: Equatable {
    public var tintColor: Color? = nil
    public var isInteractive: Bool = false

    public init(tintColor: Color? = nil, isInteractive: Bool = false) {
        self.tintColor = tintColor
        self.isInteractive = isInteractive
    }

    public static let regular = GlassStyle()

    public func tint(_ color: Color) -> GlassStyle {
        var copy = self
        copy.tintColor = color
        return copy
    }

    public func interactive() -> GlassStyle {
        var copy = self
        copy.isInteractive = true
        return copy
    }
}

public enum GlassShape: Equatable {
    case rect(cornerRadius: CGFloat)
    case circle
}

extension View {
    func glassEffect(_ style: GlassStyle = .regular, in shape: GlassShape = .rect(cornerRadius: 20)) -> some View {
        self.background(
            Group {
                switch shape {
                case .rect(let radius):
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .overlay(
                            Group {
                                if let tint = style.tintColor {
                                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                                        .fill(tint)
                                }
                            }
                        )
                        .shadow(color: Color.black.opacity(style.isInteractive ? 0.12 : 0.08),
                                radius: style.isInteractive ? 12 : 8,
                                x: 0,
                                y: style.isInteractive ? 8 : 6)
                case .circle:
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle().stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .overlay(
                            Group {
                                if let tint = style.tintColor {
                                    Circle().fill(tint)
                                }
                            }
                        )
                        .shadow(color: Color.black.opacity(style.isInteractive ? 0.12 : 0.08),
                                radius: style.isInteractive ? 10 : 6,
                                x: 0,
                                y: style.isInteractive ? 6 : 4)
                }
            }
        )
    }
}

struct LogSheetView: View {
    @EnvironmentObject var api: TuyaService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(api.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding()
            }
            .background(Color.black.opacity(0.6))
            .navigationTitle("Log")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        api.log.removeAll()
                    } label: {
                        Text("Clear")
                    }
                }
            }
        }
    }
}

