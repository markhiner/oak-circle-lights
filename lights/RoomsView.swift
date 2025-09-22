import SwiftUI

struct RoomsView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        List {
            Section("Parlor") {
                let parlorDevices = api.groupedDevices(from: api.devices)
                Text("Devices: \(parlorDevices.count)")
            }
        }
        .navigationTitle("Rooms")
    }
}

#Preview {
    NavigationStack { RoomsView().environmentObject(TuyaService()) }
}
