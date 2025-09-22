import SwiftUI

struct ScenesView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        VStack(spacing: 16) {
            // Scene buttons
            HStack(spacing: 12) {
                ForEach(SceneKind.allCases) { scene in
                    Button(scene.rawValue) {
                        Task { await api.runScene(scene) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(api.busy)
                }
            }
            .padding(.horizontal)

            // Log output
            List(api.log.reversed(), id: \.self) { line in
                Text(line)
                    .font(.subheadline)
            }
        }
        .navigationTitle("Scenes")
    }
}

#Preview {
    NavigationStack { ScenesView().environmentObject(TuyaService()) }
}
