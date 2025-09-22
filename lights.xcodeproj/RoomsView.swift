import SwiftUI

struct RoomsView: View {
    @EnvironmentObject var api: TuyaService

    private struct Room: Identifiable { let id = UUID(); let name: String; let deviceNames: [String] }

    private var rooms: [Room] {
        [
            Room(name: "Parlor", deviceNames: api.devices.filter { $0.name.hasPrefix("Parlor ") }.map { $0.name }),
            Room(name: "Hall", deviceNames: api.devices.filter { ["Hall Tall", "Hall Ceiling"].contains($0.name) }.map { $0.name }),
            Room(name: "Porches", deviceNames: api.devices.filter { ["Front Porch", "Back Porch"].contains($0.name) }.map { $0.name }),
            Room(name: "Library", deviceNames: api.devices.filter { ["Library Tall", "Library Table"].contains($0.name) }.map { $0.name }),
            Room(name: "Mark Bedroom", deviceNames: api.devices.filter { $0.name == "Edison" || $0.name.hasPrefix("Mark Ceiling") || $0.name == "Upstairs Bath" }.map { $0.name }),
            Room(name: "Ann Bedroom", deviceNames: api.devices.filter { $0.name.hasPrefix("Ann's Bedroom") }.map { $0.name })
        ]
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(rooms) { room in
                    ZStack {
                        glassBackground
                        VStack(alignment: .leading, spacing: 10) {
                            Text(room.name).font(.headline)
                            HStack(spacing: 8) {
                                Button { Task { await apply(preset: "max", to: room) } } label: { Text("Day") }
                                    .buttonStyle(PillButtonStyle(color: .blue))
                                Button { Task { await apply(preset: "mid", to: room) } } label: { Text("Dim") }
                                    .buttonStyle(PillButtonStyle(color: .orange))
                                Button { Task { await apply(preset: "min", to: room) } } label: { Text("Night") }
                                    .buttonStyle(PillButtonStyle(color: .green))
                                Button { Task { await apply(preset: "off", to: room) } } label: { Text("Off") }
                                    .buttonStyle(PillButtonStyle(color: Color(.sRGB, red: 55/255, green: 65/255, blue: 81/255, opacity: 1)))
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .navigationTitle("Rooms")
    }

    private func apply(preset: String, to room: Room) async {
        let map = Dictionary(uniqueKeysWithValues: api.devices.map { ($0.name, $0.id) })
        let ids = room.deviceNames.compactMap { map[$0] }
        await withTaskGroup(of: Void.self) { g in
            for id in ids { g.addTask { await api.applyPreset(groupOrDeviceId: id, preset: preset) } }
        }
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

#Preview { RoomsView().environmentObject(TuyaService()) }
