import SwiftUI

enum SceneKind: String, CaseIterable, Identifiable {
    case parlorMood = "Parlor Mood"
    case libraryMood = "Library Mood"
    case upstairsMood = "Upstairs Mood"
    case hallMood = "Hall Mood"

    var id: String { rawValue }
}

struct ScenesView: View {
    @EnvironmentObject var api: TuyaService

    var body: some View {
        VStack(spacing: 16) {
            // Scene buttons
            HStack(spacing: 12) {
                ForEach(SceneKind.allCases) { scene in
                    Button(scene.rawValue) {
                        Task {
                            switch scene {
                            case .parlorMood:
                                await api.runParlorMood()
                            case .libraryMood:
                                await api.runLibraryMood()
                            case .upstairsMood:
                                await api.runUpstairsMood()
                            case .hallMood:
                                await api.runHallMood()
                            }
                        }
                    }
                    .buttonStyle(TapButtonStyle())
                    .disabled(api.busy)
                }
            }
            .padding(.horizontal)

            // Log output
            List(Array(api.log.reversed()), id: \.self) { line in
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
