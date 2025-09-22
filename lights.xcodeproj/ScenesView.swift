import SwiftUI

struct ScenesView: View {
    @EnvironmentObject var api: TuyaService

    private struct SceneItem: Identifiable { let id = UUID(); let name: String; let action: () async -> Void }

    private var items: [SceneItem] {
        [
            SceneItem(name: "All off") { await api.runScene(.allOff) },
            SceneItem(name: "Daytime") { await api.runScene(.day) },
            SceneItem(name: "Afternoon") { await api.runScene(.day) },
            SceneItem(name: "Evening") { await api.runScene(.evening) },
            SceneItem(name: "Night") { await api.runScene(.nite) },
            SceneItem(name: "Mood") { await applyParlorMood() }
        ]
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(items) { item in
                    Button {
                        Task { await item.action() }
                    } label: {
                        ZStack { glassBackground
                            HStack {
                                Text(item.name).font(.headline)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.padding(12)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(api.busy)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .navigationTitle("Scenes")
    }

    private func applyParlorMood() async {
        func device(named name: String) -> TuyaDevice? { api.devices.first { $0.name == name } }
        let spot = device(named: "Parlor spot")
        let ceilings = (1...6).compactMap { device(named: "Parlor Ceiling \($0)") }
        let talls = [device(named: "Parlor Tall"), device(named: "Parlor Tall 2")].compactMap { $0 }
        let table = device(named: "Parlor Table")
        let reading = device(named: "Parlor Reading")
        await withTaskGroup(of: Void.self) { g in
            if let spot { g.addTask { await api.setColour(spot.id, h: 240, s: 550, v: 1000) } }
            for c in ceilings { g.addTask { await api.setColour(c.id, h: 240, s: 550, v: 1000) } }
            for t in talls { g.addTask { await api.setColour(t.id, h: 30, s: 500, v: 1000) } }
            if let table { g.addTask { await api.setWhite(table.id, kelvin: 3500, brightnessPct: 20) } }
            if let reading { g.addTask { await api.setWhite(reading.id, kelvin: 3500, brightnessPct: 20) } }
        }
        api.log.append("✅ Parlor Mood Applied")
    }

    private var glassBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(
                LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            )
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.04))
                    .blur(radius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 3)
    }
}

#Preview { ScenesView().environmentObject(TuyaService()) }
