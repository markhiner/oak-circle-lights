import SwiftUI
import UIKit

/// A button style that plays the tap sound on press.
struct TapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { isPressed in
                if isPressed {
                    TapSoundPlayer.shared.playTap()
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
    }
}

