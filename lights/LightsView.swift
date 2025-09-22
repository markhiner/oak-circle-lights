import SwiftUI

struct LightsView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        List(api.devices) { device in
            HStack {
                VStack(alignment: .leading) {
                    Text(device.name)
                    Text(device.category.uppercased())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("On") {
                    Task { await api.applyPreset(groupOrDeviceId: device.id, preset: "mid") }
                }
                .buttonStyle(.bordered)
                Button("Off") {
                    Task { await api.applyPreset(groupOrDeviceId: device.id, preset: "off") }
                }
                .buttonStyle(.bordered)
            }
        }
        .navigationTitle("Lights")
    }
}

#Preview {
    NavigationStack { LightsView().environmentObject(TuyaService()) }
}
