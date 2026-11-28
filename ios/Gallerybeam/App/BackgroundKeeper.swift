import Foundation
@preconcurrency import AVFoundation

/// Keeps Gallerybeam running after you leave it, so sharing doesn't pause.
///
/// iOS has no background mode for servers. The only one that keeps an app
/// running indefinitely without location is audio, so while you're away this
/// plays silence (mixed with other apps, so your music keeps playing).
/// Used only when "Keep sharing in the background" is switched on.
///
/// App Store review rejects silent audio (guideline 2.5.4), even as an
/// opt-in. It's fine for builds you install yourself from Xcode.
@MainActor
final class BackgroundKeeper {
    private var player: AVAudioPlayer?
    private var interruptions: NSObjectProtocol?

    var isRunning: Bool { player != nil }

    func start() {
        guard player == nil else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            let p = try AVAudioPlayer(data: Self.silence)
            p.numberOfLoops = -1
            p.volume = 0
            guard p.play() else { return }
            player = p
        } catch {
            print("Gallerybeam: couldn't keep running in the background: \(error)")
            return
        }
        // A phone call or another app taking audio stops playback; carry on afterwards.
        interruptions = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
            MainActor.assumeIsolated {
                try? AVAudioSession.sharedInstance().setActive(true)
                self?.player?.play()
            }
        }
    }

    func stop() {
        guard let p = player else { return }
        p.stop()
        player = nil
        if let interruptions { NotificationCenter.default.removeObserver(interruptions) }
        interruptions = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// One second of silent 8 kHz, 16-bit mono audio as a WAV file.
    private static let silence: Data = {
        let rate: UInt32 = 8000
        let samples = Data(count: Int(rate) * 2)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + UInt32(samples.count))
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples.count))
        d.append(samples)
        return d
    }()
}
