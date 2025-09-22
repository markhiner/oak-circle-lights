import SwiftUI

struct RoomView: View {
    let room: Room
    @EnvironmentObject var api: TuyaService
    
    @State private var lights: [RoomLight]
    @State private var activeScene: String?
    @State private var sunrise: Date = Date.now.addingTimeInterval(-3600 * 6)
    @State private var sunset: Date = Date.now.addingTimeInterval(3600 * 6)
    
    init(room: Room) {
        self.room = room
        _lights = State(initialValue: RoomInventory.lights(for: room))
    }
    
    var body: some View {
        VStack(spacing: 20) {
            Text(room.displayName)
                .font(.largeTitle.bold())
                .padding(.top)
            
            Section("Room Control") {
                HStack(spacing: 16) {
                    sceneButton(systemName: "lightbulb.max", sceneID: "max")
                    sceneButton(systemName: "lightbulb.min", sceneID: "min")
                    sceneButton(systemName: "lightbulb", sceneID: "mid")
                    sceneButton(systemName: "lightbulb.slash", sceneID: "off")
                }
                .padding(.horizontal)
            }
            
            Section("Lights") {
                ForEach($lights) { $light in
                    VStack(alignment: .leading) {
                        Toggle(light.displayName, isOn: $light.isOn)
                            .onChange(of: light.isOn) { isOn in
                                Task {
                                    if isOn {
                                        let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunrise: sunrise, sunset: sunset)
                                        let ids = isGroup(light.id) ? api.ids(for: light.id) : [light.id]
                                        for id in ids {
                                            await api.setWhite(deviceId: id, kelvin: kelvin, brightnessPercent: brightnessPct(light.brightness))
                                        }
                                    } else {
                                        let ids = isGroup(light.id) ? api.ids(for: light.id) : [light.id]
                                        for id in ids {
                                            await api.setOff(deviceId: id)
                                        }
                                    }
                                }
                            }
                        
                        Slider(value: Binding(
                            get: { Double(light.brightness) },
                            set: { newVal in
                                light.brightness = Int(newVal)
                                if light.isOn {
                                    Task {
                                        let kelvin = ColorTemperatureCalculator.kelvin(now: Date(), sunrise: sunrise, sunset: sunset)
                                        let ids = isGroup(light.id) ? api.ids(for: light.id) : [light.id]
                                        for id in ids {
                                            await api.setWhite(deviceId: id, kelvin: kelvin, brightnessPercent: brightnessPct(light.brightness))
                                        }
                                    }
                                }
                            }
                        ), in: 0...1000)
                    }
                    .padding(.vertical, 4)
                }
                .padding(.horizontal)
            }
            
            Spacer()
        }
        .foregroundStyle(.white)
        .background(Color(red: 24 / 255, green: 28 / 255, blue: 35 / 255).ignoresSafeArea())
    }
    
    @ViewBuilder
    private func sceneButton(systemName: String, sceneID: String) -> some View {
        Button {
            activeScene = sceneID
            Task {
                await applyScene(sceneID)
            }
        } label: {
            Image(systemName: systemName)
                .symbolVariant(.fill)
                .foregroundStyle(activeScene == sceneID ? .yellow : .white)
                .font(.title)
                .frame(width: 48, height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.ultraThinMaterial)
                        .blendMode(.plusLighter)
                        .shadow(color: .black.opacity(0.3), radius: 7, x: 1, y: 2)
                )
        }
        .buttonStyle(.plain)
    }
    
    func applyScene(_ preset: String) async {
        for light in lights {
            await api.applyPreset(groupOrDeviceId: light.id, preset: preset)
        }
    }
    
    func isGroup(_ id: String) -> Bool {
        id.hasPrefix("GROUP_")
    }
    
    func brightnessPct(_ v: Int) -> Int {
        max(0, min(100, Int(round(Double(v) / 10.0))))
    }
}

#Preview {
    let room = RoomInventory.rooms.first ?? Room(id: "R1", displayName: "Sample Room")
    let api = TuyaService()
    RoomView(room: room)
        .environmentObject(api)
}
