import Foundation
import AVFoundation

final class TapSoundPlayer {
    static let shared = TapSoundPlayer()

    private var player: AVAudioPlayer?
    private let desiredVolume: Float = 0.4 // 40% of device output

    private init() {
        // Configure a subtle, non-intrusive audio session
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        // No need to activate; ambient + mix should blend without stealing focus

        if let url = Bundle.main.url(forResource: "tap", withExtension: "wav") {
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.volume = desiredVolume
                p.numberOfLoops = 0
                p.prepareToPlay()
                self.player = p
            } catch {
                #if DEBUG
                print("[TapSoundPlayer] Failed to initialize AVAudioPlayer: \(error)")
                #endif
                self.player = nil
            }
        } else {
            #if DEBUG
            print("[TapSoundPlayer] tap.wav not found in bundle")
            #endif
            self.player = nil
        }
    }

    func playTap() {
        guard let player else { return }
        // Restart quickly for rapid taps; keep volume subtle
        player.volume = desiredVolume
        if player.isPlaying {
            player.currentTime = 0
        }
        player.play()
    }
}
