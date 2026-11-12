import AppKit
import Foundation

/// App-side sound only. It never grants authority and never claims delivery.
@MainActor
final class ReminderSoundPlayer {
    private var sound: NSSound?

    func play() {
        let url = Bundle.main.resourceURL?
            .appendingPathComponent("sounds", isDirectory: true)
            .appendingPathComponent("reminder.wav")
        guard let url, let next = NSSound(contentsOf: url, byReference: true) else { return }
        sound?.stop()
        next.volume = 0.45
        sound = next
        next.play()
    }
}
