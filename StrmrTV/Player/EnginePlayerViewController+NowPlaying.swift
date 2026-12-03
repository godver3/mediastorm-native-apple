#if os(tvOS)
import AetherEngine
import MediaPlayer
import UIKit

/// The system's Now Playing (Control Center, the Remote app, Home Assistant through MediaRemote).
/// AVKit publishes nothing for the engine's AVPlayer on the hardware route (checked on an Apple
/// TV 4K: MediaStorm never appeared as a Now Playing client), so the engine owns an
/// MPNowPlayingSession there and we stage the identity and answer its remote commands. The
/// software route is covered by `ownsSoftwareNowPlaying`, which reads the same metadata.
extension EnginePlayerViewController {
    /// Opts the engine in; read when its native host is built, so called before any `load()`.
    func enableVideoNowPlaying() {
        engine.ownsVideoNowPlayingSession = true
        engine.ownsSoftwareNowPlaying = true
    }

    /// Stages title, subtitle and (once loaded) artwork for the native route.
    func setNowPlayingIdentity(title: String, subtitle: String?, artwork: UIImage?) {
        var info: [String: Any] = [MPMediaItemPropertyTitle: title,
                                   MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue]
        if let subtitle, !subtitle.isEmpty { info[MPMediaItemPropertyArtist] = subtitle }
        if let artwork {
            let size = artwork.size
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: size) { @Sendable _ in artwork }
        }
        engine.setVideoNowPlayingInfo(info)
    }

    /// Registers transport commands on the session the engine created for the current native
    /// host (nil on the software route, which answers them itself). Once per session object.
    func registerNowPlayingCommands() {
        guard let session = engine.videoNowPlayingSession, session !== nowPlayingCommandSession else { return }
        nowPlayingCommandSession = session
        let center = session.remoteCommandCenter
        let engine = engine
        center.playCommand.addTarget { _ in engine.play(); return .success }
        center.pauseCommand.addTarget { _ in engine.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { _ in engine.togglePlayPause(); return .success }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { _ in
            Task { await engine.seek(to: engine.currentTime + 10) }
            return .success
        }
        center.skipBackwardCommand.addTarget { _ in
            Task { await engine.seek(to: max(0, engine.currentTime - 10)) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { await engine.seek(to: event.positionTime) }
            return .success
        }
    }
}
#endif
