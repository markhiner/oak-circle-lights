import SwiftUI

struct RoomView: View {
    let room: Room
    @EnvironmentObject var api: TuyaService
    
    @State private var lights: [RoomLight]
    @State private var activeScene: String?
    @State private var sunrise: Date = Date.now.addingTimeInterval(-3600 * 6)
    @State private var sunset: Date = Date.now.addingTimeInterval(3600 * 6)
    @State private var isNight: Bool = false
    @State private var countdownTarget: Date? = nil
    @State private var nextEventName: String = "Sunset"
    @AppStorage("isNightCached") private var isNightCached: Bool = false
    
    @State private var selectedLightForColor: RoomLight? = nil
    @State private var selectedLightForDimmer: RoomLight? = nil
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
        .sheet(item: $selectedLightForDimmer) { selected in
            DimmerSheet(light: selected, initialPercent: brightnessPct(fromSliderValue: selected.brightness)) { pct in
                Task {
                    let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunset: sunset)
                    let ids = api.ids(for: selected.id)
                    let subjectName = displayName(for: selected)
                    api.logAction(room: room.displayName, subject: subjectName, setting: "\(pct)%", kelvin: kelvin, percent: pct)
                    await withTaskGroup(of: Void.self) { group in
                        for did in ids {
                            group.addTask { await api.setWhite(did, kelvin: kelvin, brightnessPct: pct) }
                        }
                    }
                }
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
                // Ensure devices are loaded to avoid a race where states all appear "off"
                if api.devices.isEmpty {
                    await api.refreshDevices()
                }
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
            countdownInline()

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
            .buttonStyle(TapButtonStyle())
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
            .buttonStyle(TapButtonStyle())
            .accessibilityLabel("Show Log")
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
    
    @ViewBuilder
    private func countdownInline() -> some View {
        if let target = countdownTarget {
            CountdownInlineView(initialTarget: target, nextEventName: nextEventName, sunrise: sunrise, sunset: sunset)
        } else {
            EmptyView()
        }
    }

private struct CountdownInlineView: View {
    let initialTarget: Date
    let nextEventName: String
    let sunrise: Date
    let sunset: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let originalTarget = initialTarget
        let finalTen: TimeInterval = 10 * 60
        let finalHour: TimeInterval = 60 * 60

        // Determine display mode: countdown, count-up (for 1 hour), or reset to next event countdown
        var displayTarget: Date = originalTarget
        var displayEventName: String = nextEventName
        var isCountingUp: Bool = false
        var countUpElapsed: TimeInterval = 0

        if now >= originalTarget {
            let elapsed = now.timeIntervalSince(originalTarget)
            if elapsed <= finalHour {
                // Count up for the next hour
                isCountingUp = true
                countUpElapsed = elapsed
            } else {
                // After one hour, reset to next event countdown
                if nextEventName == "Sunrise" {
                    if now < sunset {
                        displayTarget = sunset
                        displayEventName = "Sunset"
                    } else {
                        displayTarget = Calendar.current.date(byAdding: .day, value: 1, to: sunrise) ?? originalTarget.addingTimeInterval(24*3600)
                        displayEventName = "Sunrise"
                    }
                } else { // last event was Sunset → next is tomorrow's Sunrise
                    displayTarget = Calendar.current.date(byAdding: .day, value: 1, to: sunrise) ?? originalTarget.addingTimeInterval(24*3600)
                    displayEventName = "Sunrise"
                }
            }
        }

        // Colors and tint
        let remaining = max(0, displayTarget.timeIntervalSince(now))
        let baseColor: Color = remaining <= finalTen ? .orange : (remaining <= finalHour ? .red : .white.opacity(0.08))
        let textColor: Color = isCountingUp ? .white : (remaining <= finalTen ? .red : .white)

        // Pulse tint for countdown; fixed tint for count-up
        let tint: Color = {
            if isCountingUp {
                // Sunrise → yellow; Sunset → deep blue (slightly lighter than navy)
                if displayEventName == "Sunrise" {
                    return Color.accentYellow.opacity(0.45)
                } else {
                    return Color(.sRGB, red: 16/255, green: 24/255, blue: 64/255, opacity: 0.50)
                }
            } else {
                let period: Double = 2.0
                let t = now.timeIntervalSinceReferenceDate
                let phase = (sin((2.0 * Double.pi / period) * t) + 1.0) * 0.5 // 0...1
                let baseOpacity: Double = remaining <= finalTen ? 0.35 : (remaining <= finalHour ? 0.22 : 0.10)
                let amplitude: Double = remaining <= finalTen ? 0.35 : (remaining <= finalHour ? 0.22 : 0.06)
                return baseColor.opacity(baseOpacity + amplitude * phase)
            }
        }()

        return HStack(spacing: 6) {
            Image(systemName: displayEventName == "Sunrise" ? "sunrise.fill" : "sunset.fill")
                .foregroundStyle(.accentYellow)
                .font(.system(size: 14, weight: .semibold))

            if isCountingUp {
                let elapsedInt = max(0, Int(countUpElapsed))
                let hours = elapsedInt / 3600
                let minutes = (elapsedInt % 3600) / 60
                let seconds = elapsedInt % 60
                Text(String(format: "+%02d:%02d:%02d", hours, minutes, seconds))
                    .monospacedDigit()
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(textColor)
            } else {
                let remainingInt = max(0, Int(remaining))
                let hours = remainingInt / 3600
                let minutes = (remainingInt % 3600) / 60
                let seconds = remainingInt % 60
                Text(String(format: "%02d:%02d:%02d", hours, minutes, seconds))
                    .monospacedDigit()
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(textColor)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 999, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 999, style: .continuous)
                        .stroke(Color.white.opacity(0.24), lineWidth: 1.5)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 999, style: .continuous)
                        .fill(tint)
                )
        )
    }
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
                    ForEach(["max","min","low","mood","off"], id: \.self) { id in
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
                    labeledSceneButton(title: "Hi", systemName: "lightbulb.max", sceneID: "max")
                    labeledSceneButton(title: "Med", systemName: "lightbulb.min", sceneID: "min")
                    labeledSceneButton(title: "Lo", systemName: "lightbulb", sceneID: "low")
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
    private func countdownBar() -> some View {
        if let target = countdownTarget {
            HStack(spacing: 8) {
                Image(systemName: nextEventName == "Sunrise" ? "sunrise.fill" : "sunset.fill")
                    .foregroundStyle(.white.opacity(0.95))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(target.timeIntervalSince(context.date)))
                    let hours = remaining / 3600
                    let minutes = (remaining % 3600) / 60
                    let seconds = remaining % 60
                    Text(String(format: "%02d:%02d:%02d", hours, minutes, seconds))
                        .monospacedDigit()
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 8)
                Text(nextEventName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.28))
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
                    let subjectName = displayName(for: light.wrappedValue)
                    if light.isOn.wrappedValue {
                        api.logAction(room: room.displayName, subject: subjectName, setting: "Off", kelvin: nil)
                    } else {
                        let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunset: sunset)
                        let pct = brightnessPct(fromSliderValue: light.brightness.wrappedValue)
                        api.logAction(room: room.displayName, subject: subjectName, setting: "On", kelvin: kelvin, percent: pct)
                    }
                    light.isOn.wrappedValue.toggle()
                    Task {
                        let ids = api.ids(for: light.wrappedValue.id)
                        if light.isOn.wrappedValue {
                            let (kelvin, explain) = ColorTemperatureCalculator.debugKelvin(now: Date(), sunset: sunset)
                            api.log.append(explain)
                            for id in ids {
                                await api.setWhite(id, kelvin: kelvin, brightnessPct: brightnessPct(fromSliderValue: light.brightness.wrappedValue))
                            }
                        } else {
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
                .buttonStyle(TapButtonStyle())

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
                            .glassEffect(.regular.tint(.white.opacity(0.12)).interactive(), in: .circle)
                            .overlay(
                                Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                            )
                            // Specular rim highlight
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0.2), Color.clear],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1.5
                                    )
                                    .blendMode(.screen)
                                    .opacity(0.6)
                            )
                            // Soft gloss on the top-left
                            .overlay(
                                Circle()
                                    .fill(
                                        LinearGradient(colors: [Color.white.opacity(0.28), Color.clear],
                                                       startPoint: .topLeading, endPoint: .center)
                                    )
                                    .blur(radius: 0.8)
                                    .padding(1)
                                    .allowsHitTesting(false)
                            )
                            // Subtle bottom shading to enhance depth
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(colors: [Color.clear, Color.black.opacity(0.25)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 2
                                    )
                                    .blendMode(.multiply)
                                    .opacity(0.6)
                            )
                        Image("colorWheel")
                            .resizable()
                            .scaledToFit()
                            .padding(8)
                    }
                    .frame(width: 38, height: 38)
                }
                .buttonStyle(TapButtonStyle())

                // Dimmer button (same size/style as color)
                Button {
                    selectedLightForDimmer = light.wrappedValue
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.clear)
                            .glassEffect(.regular.tint(.white.opacity(0.12)).interactive(), in: .circle)
                            // Specular rim highlight
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0.2), Color.clear],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1.5
                                    )
                                    .blendMode(.screen)
                                    .opacity(0.6)
                            )
                            // Soft gloss on the top-left
                            .overlay(
                                Circle()
                                    .fill(
                                        LinearGradient(colors: [Color.white.opacity(0.28), Color.clear],
                                                       startPoint: .topLeading, endPoint: .center)
                                    )
                                    .blur(radius: 0.8)
                                    .padding(1)
                                    .allowsHitTesting(false)
                            )
                            // Subtle bottom shading to enhance depth
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(colors: [Color.clear, Color.black.opacity(0.25)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 2
                                    )
                                    .blendMode(.multiply)
                                    .opacity(0.6)
                            )
                        Image(systemName: selectedLightForDimmer?.id == light.wrappedValue.id ? "dial.low.fill" : "dial.low")
                            .foregroundStyle(.white)
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .frame(width: 38, height: 38)
                }
                .buttonStyle(TapButtonStyle())
                .sensoryFeedback(.selection, trigger: selectedLightForDimmer?.id == light.wrappedValue.id)
            }
            
            // Removed the inline Slider for brightness
            
        }
    }
    
    @ViewBuilder
    private func labeledSceneButton(title: String, systemName: String, sceneID: String) -> some View {
        Button {
            // Log the moment the scene button is pressed
            let settingLabel: String = {
                switch sceneID {
                case "max": return "High"
                case "min": return "Medium"
                case "low": return "Low"
                case "mood": return "Mood"
                case "off": return "Off"
                default: return sceneID
                }
            }()
            api.logAction(room: room.displayName, subject: "Control", setting: settingLabel, kelvin: (sceneID == "off" || sceneID == "mood") ? nil : ColorTemperatureCalculator.kelvin(now: Date(), sunset: sunset))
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
        .buttonStyle(TapButtonStyle())
    }
    
    func applyScene(_ preset: String) async {
        // Log scene application at the moment it's invoked (redundant with button press but ensures deep link or programmatic calls are captured)
        let sceneLabel: String = {
            switch preset {
            case "max": return "High"
            case "min": return "Medium"
            case "low": return "Low"
            case "mood": return "Mood"
            case "off": return "Off"
            default: return preset
            }
        }()
        api.logAction(room: room.displayName, subject: "Control", setting: sceneLabel, kelvin: (preset == "off" || preset == "mood") ? nil : ColorTemperatureCalculator.kelvin(now: Date(), sunset: sunset))
        
        // Special-case Mood: room-specific color scenes
        if preset == "mood" {
            switch room {
            case .parlor:
                await api.runParlorMood()
            case .library:
                await api.runLibraryMood()
            case .upstairs:
                await api.runUpstairsMood()
            case .hall:
                await api.runHallMood()
            }
            return
        }
        
        // Special-case Parlor Medium: custom scene values
        if preset == "min" && room == .parlor {
            api.logAction(room: room.displayName, subject: "Control", setting: "Medium", kelvin: nil)
            await api.runParlorMedium()
            return
        }
        
        // Special-case Parlor Low: custom scene values
        if preset == "low" && room == .parlor {
            api.logAction(room: room.displayName, subject: "Control", setting: "Low", kelvin: nil)
            await api.runParlorLow()
            return
        }
        
        // Special-case Parlor High: force explicit white points (not schedule-based)
        if preset == "max" && room == .parlor {
            let kelvinCeilingsAndOthers = 5816
            let pct = 100
            let groupIds = ["GROUP_PARLOR_CEILING", "GROUP_PARLOR_TALL", "READING_PLACEHOLDER", "TABLE_PLACEHOLDER"]
            for gid in groupIds {
                let ids = api.ids(for: gid)
                await withTaskGroup(of: Void.self) { group in
                    for did in ids {
                        group.addTask { await api.setWhite(did, kelvin: kelvinCeilingsAndOthers, brightnessPct: pct) }
                    }
                }
            }
            // Parlor spot: 5200K @ 100% regardless of time of day
            if let spotId = api.devices.first(where: { $0.name == "Parlor spot" })?.id {
                await api.setWhite(spotId, kelvin: 5200, brightnessPct: pct)
            }
            return
        }
        
        // Special-case Library Low: Library Table at 9%, Library at 3%
        if preset == "low" && room == .library {
            let (kelvin, explain) = ColorTemperatureCalculator.debugKelvin(now: Date(), sunset: sunset)
            api.log.append(explain)
            // Apply 9% to Library Table
            for did in api.ids(for: "LIB_TABLE") {
                await api.setWhite(did, kelvin: kelvin, brightnessPct: 9)
            }
            // Apply 3% to Library
            for did in api.ids(for: "LIBRARY_MAIN") {
                await api.setWhite(did, kelvin: kelvin, brightnessPct: 3)
            }
            return
        }
        
        // Brightness-only scenes; Kelvin computed from schedule at press time
        let brightnessPct: Int? = {
            switch preset {
            case "max": return 100          // High
            case "min": return 55           // Medium
            case "low": return 20           // Low
            case "off": return nil
            default: return nil
            }
        }()
        
        if preset == "off" {
            for light in lights {
                let ids = api.ids(for: light.id)
                await withTaskGroup(of: Void.self) { group in
                    for did in ids { group.addTask { await api.setOff(did) } }
                }
            }
            return
        }
        
        guard let pct = brightnessPct else { return }
        let (kelvin, explain) = ColorTemperatureCalculator.debugKelvin(now: Date(), sunset: sunset)
        api.log.append(explain)
        
        for light in lights {
            let ids = api.ids(for: light.id)
            await withTaskGroup(of: Void.self) { group in
                for did in ids {
                    group.addTask { await api.setWhite(did, kelvin: kelvin, brightnessPct: pct) }
                }
            }
        }
    }
    
    func applyColor(h: Int, s: Int) async {
        if let light = selectedLightForColor {
            api.logAction(room: room.displayName, subject: displayName(for: light), setting: "Color", kelvin: nil)
        }
        guard let id = selectedLightForColor?.id else { return }
        let ids = api.ids(for: id)
        await withTaskGroup(of: Void.self) { group in
            for did in ids { group.addTask { await api.setColour(did, h: h, s: s, v: 1000) } }
        }
    }
    
    func isGroup(_ id: String) -> Bool {
        id.hasPrefix("GROUP_")
    }
    
    /// Map slider value (0...1000) to a perceptual brightness percent (0...100).
    /// Uses a gamma curve so small slider moves at the low end produce visible dimming.
    func brightnessPct(fromSliderValue v: Int) -> Int {
        let x = max(0.0, min(1.0, Double(v) / 1000.0))
        let gamma = 2.4 // perceptual response curve
        let y = pow(x, gamma)
        var pct = Int((y * 100.0).rounded())
        if v > 0 && pct == 0 { pct = 1 } // ensure a non-zero min when slider isn't at 0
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
                
                let now2 = Date()
                if now2 < sunrise {
                    self.nextEventName = "Sunrise"
                    self.countdownTarget = sunrise
                } else if now2 < sunset {
                    self.nextEventName = "Sunset"
                    self.countdownTarget = sunset
                } else {
                    self.nextEventName = "Sunrise"
                    self.countdownTarget = Calendar.current.date(byAdding: .day, value: 1, to: sunrise)
                }
                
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
                self.countdownTarget = nil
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
    private let saturationSteps = [1000, 900, 750, 550, 350]
    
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
            .buttonStyle(TapButtonStyle())
        }
    }
}

struct DimmerSheet: View {
    let light: RoomLight
    let initialPercent: Int
    var onApply: (Int) -> Void

    @State private var sliderValue: Double = 0

    private let stops: [Int] = [2, 20, 40, 60, 80, 100]

    var body: some View {
        VStack(spacing: 16) {
            Text("Brightness")
                .font(.headline)
                .foregroundStyle(.tint)

            Slider(value: Binding(
                get: { sliderValue },
                set: { sliderValue = $0 }
            ), in: 0...100, onEditingChanged: { editing in
                if !editing {
                    let snapped = snapPercent(Int(round(sliderValue)))
                    sliderValue = Double(snapped)
                    onApply(snapped)
                }
            })
            .tint(Color.accentColor)

            HStack {
                ForEach(stops, id: \.self) { pct in
                    Text("\(pct)%")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding()
        .onAppear {
            sliderValue = Double(initialPercent)
        }
        .background(.ultraThinMaterial)
    }

    private func snapPercent(_ p: Int) -> Int {
        var best = stops.first ?? 0
        var bestDist = Int.max
        for v in stops {
            let d = abs(v - p)
            if d < bestDist {
                bestDist = d
                best = v
            }
        }
        return best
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
    /// A very light translucent style. Good for background chrome that shouldn't compete.
    public static let subtle = GlassStyle().tint(Color.white.opacity(0.06))
    /// A balanced translucent style. Good for cards and panels.
    public static let medium = GlassStyle().tint(Color.white.opacity(0.10))
    /// A stronger translucent style. Good for emphasis and headers.
    public static let prominent = GlassStyle().tint(Color.white.opacity(0.20))

    /// Accent-tinted style for interactive elements.
    public static let accent = GlassStyle().tint(Color.accentColor.opacity(0.18))
    /// Success/confirmation tint.
    public static let success = GlassStyle().tint(Color.green.opacity(0.18))
    /// Warning/caution tint.
    public static let warning = GlassStyle().tint(Color.orange.opacity(0.18))
    /// Destructive/error tint.
    public static let danger = GlassStyle().tint(Color.red.opacity(0.18))

    /// Interactive variants (stronger shadow) for common presets.
    public static let regularInteractive = GlassStyle.regular.interactive()
    public static let subtleInteractive = GlassStyle.subtle.interactive()
    public static let mediumInteractive = GlassStyle.medium.interactive()
    public static let prominentInteractive = GlassStyle.prominent.interactive()
    public static let accentInteractive = GlassStyle.accent.interactive()
    public static let successInteractive = GlassStyle.success.interactive()
    public static let warningInteractive = GlassStyle.warning.interactive()
    public static let dangerInteractive = GlassStyle.danger.interactive()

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
        self.background(alignment: .center) {
            if case .rect(let radius) = shape {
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
            } else {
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

