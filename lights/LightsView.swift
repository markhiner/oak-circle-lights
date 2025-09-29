import SwiftUI

struct LightsView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        List {
            ForEach(api.devices) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(device.name)
                        Text(device.category.uppercased())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("On") {
                        Task { await api.setWhite(device.id, kelvin: 4000, brightnessPct: 20) }
                    }
                    .buttonStyle(.bordered)
                    Button("Off") {
                        Task { await api.setOff(device.id) }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("Lights")
    }
}

#Preview {
    NavigationStack { LightsView().environmentObject(TuyaService()) }
}
