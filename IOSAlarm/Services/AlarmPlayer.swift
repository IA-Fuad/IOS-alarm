import AVFoundation
import AudioToolbox

/// Plays alarm tones in the app: looping while an alarm rings in the foreground,
/// or once when previewing a sound.
final class AlarmPlayer {
    static let shared = AlarmPlayer()

    private var player: AVAudioPlayer?
    private var vibrationTimer: Timer?

    func play(_ sound: AlarmSound, loop: Bool) {
        stop()
        if loop {
            vibrate()
            vibrationTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                self?.vibrate()
            }
        }
        guard let file = sound.fileName,
              let url = Bundle.main.url(forResource: file, withExtension: nil) else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.numberOfLoops = loop ? -1 : 0
        player?.play()
    }

    func stop() {
        vibrationTimer?.invalidate()
        vibrationTimer = nil
        guard player != nil else { return }
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func vibrate() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}
