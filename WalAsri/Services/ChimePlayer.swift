import AVFoundation
import Foundation
import os

/// Plays our self-made gentle chime (~50 KB .caf) on demand and frees AVAudioPlayer immediately after playback.
@MainActor
final class ChimePlayer: NSObject, AVAudioPlayerDelegate {
    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "Audio")
    private var player: AVAudioPlayer?

    func play(volume: Float = 0.85) {
        stop()
        guard let url = L10n.chimeURL() else {
            logger.warning("chime.caf resource missing")
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.volume = min(1.0, max(0.0, volume))
            p.prepareToPlay()
            p.play()
            self.player = p
        } catch {
            logger.error("Failed to play chime: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        player?.stop()
        player = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.player = nil
        }
    }
}
