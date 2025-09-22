import SwiftUI

struct ParlorView: View {
    @EnvironmentObject var api: TuyaService

    @State private var colorEditorDevice: TuyaDevice? = nil
    @State private var colorHue: Double = 240
    @State private var colorSat: Double = 700

    private let preferredOrder: [String] = [
        "Parlor Reading",
        "Parlor Ceiling 1","Parlor Ceiling 2","Parlor Ceiling 3",
        "Parlor Ceiling 4","Parlor Ceiling 5","Parlor Ceiling 6",
        "Parlor Spot",
        "Parlor Table",
        "Parlor Tall",
        "Parlor Tall 2"
    ]

    private func device(named name: String) -> TuyaDevice? {
        api.devices.first { $0.name == name }
    }

    private var parlorDevicesOrdered: [TuyaDevice] {
        let parlor = api.devices.filter { $0.name.hasPrefix("Parlor ") }
        // sort by our preferred order; unknowns go to end alphabetically
        let orderIndex: [String:Int] = Dictionary(uniqueKeysWithValues: preferredOrder.enumerated().map { ($1, $0) })
        return parlor.sorted { a, b in
            let ia = orderIndex[a.name] ?? Int.max
            let ib = orderIndex[b.name] ?? Int.max
            if ia != ib { return ia < ib }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // Group IDs for parlor groups
    private var parlorGroupIDs: [String] {
        // from api groupedDevices, filter groups with 'Parlor ' prefix
        api.groupedDevices(from: api.devices)
            .filter { $0.name.hasPrefix("Parlor ") }
            .map { $0.id }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("Parlor Lights").font(.title3).bold().foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal)

                // Parlor presets mapped to grouped IDs and individual parlor devices where appropriate
                HStack(spacing: 10) {
                    Button {
                        Task {
                            await parlorApply(preset: "max")
                        }
                    } label {
                        Text("Day")
                    }
                    .buttonStyle(pill(color: .blue))
                    .disabled(api.busy)

                    Button {
                        Task {
                            await parlorApply(preset: "mid")
                        }
                    } label {
                        Text("Dim")
                    }
                    .buttonStyle(pill(color: .orange))
                    .disabled(api.busy)

                    Button {
                        Task {
                            await parlorApply(preset: "min")
                        }
                    } label {
                        Text("Night")
                    }
                    .buttonStyle(pill(color: .green))
                    .disabled(api.busy)

                    Button {
                        Task {
                            await parlorApply(preset: "off")
                        }
                    } label {
                        Text("Off")
                    }
                    .buttonStyle(pill(color: Color(.sRGB, red: 55/255, green: 65/255, blue: 81/255, opacity: 1)))
                    .disabled(api.busy)
                }
                .padding(.horizontal)

                // Parlor Mood button
                HStack {
                    Button {
                        Task { await applyParlorMood() }
                    } label: {
                        Text("Parlor Mood")
                            .font(.headline)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(pill(color: .purple))
                    .disabled(api.busy)
                }
                .padding(.horizontal)

                // Individual Parlor lights list ordered and styled with liquid glass row
                LazyVStack(spacing: 10) {
                    ForEach(parlorDevicesOrdered) { d in
                        ZStack {
                            glassBackground
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(d.name).font(.headline)
                                    Spacer()
                                    if !d.online { Circle().fill(Color.red).frame(width: 10, height: 10) }
                                }
                                HStack(spacing: 8) {
                                    Button {
                                        Task {
                                            await api.applyPreset(groupOrDeviceId: d.id, preset: "max")
                                        }
                                    } label: {
                                        Image(systemName: "lightbulb.max")
                                    }
                                    .buttonStyle(DarkToggleButtonStyle())
                                    .disabled(!d.online || api.busy)

                                    Button {
                                        Task {
                                            await api.applyPreset(groupOrDeviceId: d.id, preset: "min")
                                        }
                                    } label: {
                                        Image(systemName: "lightbulb.min")
                                    }
                                    .buttonStyle(DarkToggleButtonStyle())
                                    .disabled(!d.online || api.busy)

                                    Button {
                                        Task {
                                            await api.applyPreset(groupOrDeviceId: d.id, preset: "mid")
                                        }
                                    } label: {
                                        Image(systemName: "lightbulb")
                                    }
                                    .buttonStyle(DarkToggleButtonStyle())
                                    .disabled(!d.online || api.busy)

                                    Button {
                                        Task {
                                            await api.applyPreset(groupOrDeviceId: d.id, preset: "off")
                                        }
                                    } label: {
                                        Image(systemName: "lightbulb.slash")
                                    }
                                    .buttonStyle(DarkToggleButtonStyle())
                                    .disabled(!d.online || api.busy)

                                    Spacer()

                                    Button {
                                        // Setup color editor values
                                        colorEditorDevice = d
                                        colorHue = Double(d.colorHue ?? 240)
                                        colorSat = Double(d.colorSat ?? 700)
                                    } label: {
                                        Image(systemName: "drop.halffull")
                                    }
                                    .buttonStyle(DarkToggleButtonStyle())
                                    .disabled(!d.online || api.busy)
                                }
                            }
                            .padding(12)
                        }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .sheet(item: $colorEditorDevice) { device in
            ColorEditorView(
                device: device,
                hue: $colorHue,
                saturation: $colorSat,
                onApply: { h, s in
                    Task { await api.setColour(device.id, h: Int(h.rounded()), s: Int(s.rounded()), v: 1000) }
                }
            )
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

    private func parlorApply(preset: String) async {
        // Apply preset to all parlor group IDs and individual parlor devices where not grouped
        let devices = api.devices.filter { $0.name.hasPrefix("Parlor ") }
        let groupedIds = Set(parlorGroupIDs)
        // Apply to groups first
        await withTaskGroup(of: Void.self) { g in
            for groupId in parlorGroupIDs {
                g.addTask {
                    await api.applyPreset(groupOrDeviceId: groupId, preset: preset)
                }
            }
            // Apply to devices which are not part of any group
            // Since we have no info on device groups, assume devices not in any grouped device IDs
            for d in devices where !groupedIds.contains(d.id) {
                g.addTask {
                    await api.applyPreset(groupOrDeviceId: d.id, preset: preset)
                }
            }
        }
    }

    private func applyParlorMood() async {
        // spot + ceilings -> blue (h:240 s:550 v:1000)
        // parlor tall and tall 2 -> orange (h:30 s:500 v:1000)
        // table and reading -> white 3500K 20%

        let spot = device(named: "Parlor Spot")
        let ceilings = (1...6).compactMap { device(named: "Parlor Ceiling \($0)") }
        let talls = [device(named: "Parlor Tall"), device(named: "Parlor Tall 2")].compactMap { $0 }
        let table = device(named: "Parlor Table")
        let reading = device(named: "Parlor Reading")

        await withTaskGroup(of: Void.self) { g in
            if let spot {
                g.addTask { await api.setColour(spot.id, h: 240, s: 550, v: 1000) }
            }
            for c in ceilings {
                g.addTask { await api.setColour(c.id, h: 240, s: 550, v: 1000) }
            }
            for t in talls {
                g.addTask { await api.setColour(t.id, h: 30, s: 500, v: 1000) }
            }
            if let table {
                g.addTask { await api.setWhite(table.id, kelvin: 3500, brightnessPct: 20) }
            }
            if let reading {
                g.addTask { await api.setWhite(reading.id, kelvin: 3500, brightnessPct: 20) }
            }
        }
        api.log.append("✅ Parlor Mood Applied")
    }
}

private struct PillButtonStyle: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(color)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private extension ButtonStyle where Self == PillButtonStyle {
    static func pill(color: Color) -> PillButtonStyle { PillButtonStyle(color: color) }
}

#Preview {
    ParlorView().environmentObject(TuyaService())
}
