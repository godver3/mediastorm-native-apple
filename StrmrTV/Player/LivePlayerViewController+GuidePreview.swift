import AetherEngine
import AVKit
import UIKit

/// Opening the channel the guide's preview is playing: the player adopts the preview's stream
/// (the same tune on the same shared engine) instead of tuning, and closing hands it back still
/// playing (`LiveGuidePreview`).
///
/// Display matching: the preview plays with it off, so the guide keeps its own mode. With Match
/// Content on, adopting reloads the stream in place with matching on, which writes the channel's
/// frame rate and dynamic range (the panel switches once, as on any tune). Handing back clears the
/// criteria so the guide returns to the panel's default mode, without reloading the stream.
extension LivePlayerViewController {
    /// Takes over the adopted tune's state before the engine binding, so its first frame (already
    /// up) is credited to this tune as a tune's own would be.
    func applyAdoptedTune() {
        guard let adopted else { return }
        let tune = adopted.tune
        audioOffsetKey = AudioOffsetStore.Key.live(channel.id)
        lastTune = Date()
        sessionID = tune.sessionID
        tunedURL = tune.url
        tuneIsDirect = tune.sessionID == nil
        if adopted.rememberedHLS { hlsMode = .remembered }
        if channel.hasStremioSources {
            stremioFailover.noteTuned(index: tune.stremioStreamIndex ?? channel.stremioStreamIndex,
                                      available: tune.stremioStreamIndexes)
        }
        timeshiftWindow = tuneIsDirect ? Self.timeshiftWindowSeconds : tune.sessionTimeshiftSeconds
        playlistURL = tuneIsDirect ? nil : tune.url
        log.notice("adopting the guide preview's \(self.channel.name) (\(self.tuneIsDirect ? "direct" : "hls session"))")
    }

    /// On appearing: the rest of a tune's setup, and the display match when Match Content is on.
    func finishAdoption() {
        applyTimeshiftMode()
        startKeepAlive()
        startServerCaptions()
        if case .paused = engine.state { engine.play() }
        guard matchContent else { return }
        log.notice("adopted stream: reloading in place with display matching")
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await engine.reloadAtCurrentPosition {
                    $0.matchContentEnabled = true
                    $0.displayCriteriaOwner = .engine
                }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, !didFinish else { return }
                log.notice("adopted stream: matching reload failed (\(error.localizedDescription)), tuning")
                tune()
            }
        }
    }

    /// On close: the stream goes back to the guide's preview when it is still the live channel the
    /// guide has focused. False to stop it as usual.
    func handBackToPreview() -> Bool {
        #if os(tvOS)
        guard !inCatchupArchive, let url = tunedURL, engine.hasFirstFrameReadyForDisplay,
              !timeshifting || engine.clock.behindLiveSeconds < Self.handBackLiveSlack else { return false }
        switch engine.state {
        case .playing, .paused: break
        default: return false
        }
        let back = LivePreviewTune(
            channel: channel,
            tune: LiveTune(url: url, sessionID: sessionID, stremioStreamIndex: channel.stremioStreamIndex,
                           stremioStreamIndexes: nil,
                           sessionTimeshiftSeconds: tuneIsDirect ? nil : timeshiftWindow),
            rememberedHLS: hlsMode != .asConfigured)
        guard LiveGuidePreview.active?.takeBack(back) == true else { return false }
        // The preview owns the session now: stop only this player's timers.
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        stopServerCaptions()
        sessionID = nil
        if matchContent {
            // Back to the panel's default mode for the guide; the engine notices the manager
            // dropped its criteria and writes them again on the next full-screen tune (AE#678).
            view.window?.avDisplayManager.preferredDisplayCriteria = nil
        }
        engine.play()
        log.notice("handed \(self.channel.name) back to the guide preview")
        return true
        #else
        return false
        #endif
    }

    /// A rewound timeshift further back than this is not handed back: the guide shows live.
    static let handBackLiveSlack: Double = 10
}
