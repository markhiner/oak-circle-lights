import SwiftUI

struct ParlorView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        List(api.groupedDevices(from: api.devices)) { device in
            HStack {
                Image(systemName: device.online ? "lightbulb.fill" : "lightbulb")
                    .foregroundStyle(device.online ? .yellow : .gray)
                Text(device.name)
                Spacer()
                if device.category == "group" {
                    Text("Group")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if api.devices.isEmpty {
                ContentUnavailableView("No Devices", systemImage: "lightbulb.slash", description: Text("Pull to refresh"))
            }
        }
        .navigationTitle("Parlor")
    }
}

#Preview {
    NavigationStack { ParlorView().environmentObject(TuyaService()) }
}
