import SwiftUI

struct LightsView: View {
    @EnvironmentObject var api: TuyaService
    @State private var filterText: String = ""
    @State private var colorEditorDevice: TuyaDevice? = nil
    @State private var colorHue: Double = 240
    @State private var colorSat: Double = 700

    private var filteredDevices: [TuyaDevice] {
        let grouped = api.groupedDevices(from: api.devices)
        guard !filterText.isEmpty else { return grouped }
        return grouped.filter { $0.name.localizedCaseInsensitiveContains(filterText) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white)
                TextField("Filter devices…", text: $filterText)
                    .textInputAutocapitalization(.none)
                    .disableAutocorrection(true)
                    .foregroundStyle(.white)
                if !filterText.isEmpty { Button { filterText = "" } label: { Image(systemName: "xmark.circle.fill") } }
            }
            .padding(10)
            .background(Color(.sRGB, red: 55/255, green: 65/255, blue: 81/255, opacity: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(filteredDevices) { d in
                        ZStack {
                            glassBackground
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(d.name).font(.headline).lineLimit(1)
                                        Text(d.category.uppercased()).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if !d.online { Circle().fill(Color.red).frame(width: 10, height: 10) }
                                }
                                HStack(spacing: 8) {
                                    Button { Task { await api.applyPreset(groupOrDeviceId: d.id, preset: "max") } } label: { Image(systemName: "lightbulb.max") }
                                        .buttonStyle(DarkToggleButtonStyle())
                                        .disabled(!d.online || api.busy)
                                    Button { Task { await api.applyPreset(groupOrDeviceId: d.id, preset: "min") } } label: { Image(systemName: "lightbulb.min") }
                                        .buttonStyle(DarkToggleButtonStyle())
                                        .disabled(!d.online || api.busy)
                                    Button { Task { await api.applyPreset(groupOrDeviceId: d.id, preset: "mid") } } label: { Image(systemName: "lightbulb") }
                                        .buttonStyle(DarkToggleButtonStyle())
                                        .disabled(!d.online || api.busy)
                                    Button { Task { await api.applyPreset(groupOrDeviceId: d.id, preset: "off") } } label: { Image(systemName: "lightbulb.slash") }
                                        .buttonStyle(DarkToggleButtonStyle())
                                        .disabled(!d.online || api.busy)
                                    Spacer()
                                    Button { colorEditorDevice = d } label: { Image(systemName: "drop.halffull") }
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
        }
        .navigationTitle("Lights")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await api.refreshDevices() }
                } label: {
                    if api.busy {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .sheet(item: $colorEditorDevice) { device in
            ColorEditorView(device: device, hue: $colorHue, saturation: $colorSat) { h, s in
                Task { await api.setColour(device.id, h: Int(h.rounded()), s: Int(s.rounded()), v: 1000) }
            }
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

#Preview { LightsView().environmentObject(TuyaService()) }
