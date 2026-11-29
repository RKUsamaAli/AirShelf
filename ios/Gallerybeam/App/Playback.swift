import AVFoundation

/// Video and slideshow playback, on the iPhone or on a TV through AirPlay.
///
/// The app declares the "Audio, AirPlay, and Picture in Picture" background
/// mode, so while something plays (usually on a TV) iOS keeps Gallerybeam
/// running when you switch apps or lock the phone. That's the purpose Apple
/// made the mode for, and the reason it's in the app.
@MainActor
enum Playback {
    /// The player on screen, if any (held weakly: the view owns it).
    static weak var player: AVPlayer?

    /// True while a video or slideshow is playing.
    static var isPlaying: Bool { player?.timeControlStatus == .playing }

    /// Sets up a player for the phone screen or AirPlay, and registers it.
    static func makePlayer(_ item: AVPlayerItem) -> AVPlayer {
        activateSession()
        let p = AVPlayer(playerItem: item)
        p.allowsExternalPlayback = true
        // With a TV connected by AirPlay or a cable, play the video on it full screen.
        p.usesExternalPlaybackWhileExternalScreenIsActive = true
        player = p
        return p
    }

    /// Playback category, so sound plays with the silent switch on and keeps
    /// going over AirPlay when the phone is locked.
    static func activateSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .moviePlayback)
        try? s.setActive(true)
    }

    static func stop(_ p: AVPlayer?) {
        p?.pause()
        if player === p {
            player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }
}
