import Foundation
import AudioToolbox

final class TapSoundPlayer {
    static let shared = TapSoundPlayer()

    private var soundID: SystemSoundID = 0

    private init() {
        // Attempt to load tap.wav from the main bundle
        if let url = Bundle.main.url(forResource: "tap", withExtension: "wav") {
            AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
        }
    }

    deinit {
        if soundID != 0 {
            AudioServicesDisposeSystemSoundID(soundID)
        }
    }

    func playTap() {
        if soundID != 0 {
            AudioServicesPlaySystemSound(soundID)
        } else {
            // Fallback to a system click if the custom sound isn't available
            AudioServicesPlaySystemSound(1104) // Tock
        }
    }
}
