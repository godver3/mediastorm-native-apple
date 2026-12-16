import AetherEngine
import Combine
import SwiftUI

/// A channel the guide's preview has tuned: what the full-screen player adopts on Select, and
/// what it hands back on close.
struct LivePreviewTune {
    let channel: LiveChannel
    let tune: LiveTune
    /// Opened as HLS because this source is remembered as needing it (`LiveHLSPreference`).
    let rememberedHLS: Bool
}

#if os(tvOS)
/// The guide's preview (a device setting, off by default, switched on the Live page's More
/// menu): Select on a channel plays it in the info panel, as a traditional guide's
/// picture-in-guide, and keeps playing as focus moves; Select again on the channel playing opens
/// it full screen, Select on another channel switches the preview to it. It is the full-screen player's own stream: tuned as the
/// player tunes (`/api/live/hls/start`, direct or HLS) on the shared engine, with display matching
/// off. Select hands it to `LivePlayerViewController`, which adopts it without tuning (`handOff`);
/// closing the player hands it back still playing (`takeBack`), so neither way reloads.
@MainActor
final class LiveGuidePreview: ObservableObject {
    static let settingKey = "live.guidePreview"
    /// Large: a bigger picture, with a taller info panel to hold it.
    static let largeKey = "live.guidePreviewLarge"
    /// Largest: bigger again (wins over Large), with the panel taller still.
    static let largestKey = "live.guidePreviewLargest"
    /// The guide on screen, so opening a channel can take its stream.
    private(set) weak static var active: LiveGuidePreview?

    @Published private(set) var channel: LiveChannel?
    @Published private(set) var failed = false
    @Published private(set) var hasPicture = false

    /// The preview holds the engine. Only then is its surface in the panel: a bound surface
    /// re-binds on every SwiftUI update, and would pull the picture off the full-screen player.
    @Published private(set) var ownsEngine = false
    private var tuned: LivePreviewTune? { didSet { ownsEngine = tuned != nil } }
    private var wanted: LiveChannel?
    /// The channel Select started in the panel (tuning or playing); Select on it again goes full screen.
    private var previewing: LiveChannel?
    /// The channel that went full screen: back in the guide it plays in the panel again, retuned
    /// when the player could not hand its stream back (`takeBack`).
    private var reopen: LiveChannel?
    private var tuneTask: Task<Void, Never>?
    /// The full-screen player holds the engine (or is opening a channel): nothing tunes here.
    private var paused = false
    private var keepAliveTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let log = AppLog(category: "live")

    var engine: AetherEngine? { PlaybackCoordinator.shared.sharedEngine }

    init() {
        // Back from the full-screen player: the focused channel plays again, unless the player
        // handed its stream back (`takeBack`).
        PlaybackCoordinator.shared.$sessionsEnded.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resume() }
            .store(in: &cancellables)
        engine?.$hasFirstFrameReadyForDisplay
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ready in self?.hasPicture = ready && self?.tuned != nil }
            .store(in: &cancellables)
        engine?.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self, tuned != nil, !paused else { return }
                switch state {
                case .ended: gaveUp("end of stream")
                case let .error(message): gaveUp(message)
                default: break
                }
            }
            .store(in: &cancellables)
    }

    /// The guide appeared, with the preview on.
    func activate() { Self.active = self }

    /// Focus moved to `channel` (nil: off the guide's rows). Nothing tunes or stops on focus: the
    /// channel playing keeps playing until Select picks another.
    func focus(_ channel: LiveChannel?) {
        guard let channel else { return }
        wanted = channel
    }

    /// Select on `channel`'s cell. True: the preview took it (it starts playing in the panel).
    /// False: it is already the preview's channel, so the caller opens it full screen.
    func select(_ channel: LiveChannel) -> Bool {
        wanted = channel
        if previewing?.id == channel.id, !failed { return false }
        paused = false
        previewing = channel
        tuneTask?.cancel()
        tuneTask = Task { [weak self] in await self?.tune(channel) }
        return true
    }

    /// `next` is opening full screen. The preview's own channel, playing, goes to the player as is
    /// (the session with it); anything else stops, and the player tunes for itself.
    func handOff(to next: LiveChannel) -> LivePreviewTune? {
        tuneTask?.cancel()
        previewing = nil
        reopen = next
        guard let tuned, tuned.channel.id == next.id, hasPicture, !failed else {
            stop()
            return nil
        }
        paused = true
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        self.tuned = nil
        log.info("guide preview: \(next.name) goes full screen as it plays")
        return tuned
    }

    /// The full-screen player stepped to `next`: back in the guide, that channel plays in the panel
    /// (when the player can't hand its stream back) rather than the one that went full screen.
    func playerMoved(to next: LiveChannel) {
        guard paused, reopen != nil else { return }
        reopen = next
        wanted = next
    }

    /// The player closed on `back`, still playing: the preview carries on with it when it is the
    /// focused channel. False when the guide wants something else; the player stops it then.
    func takeBack(_ back: LivePreviewTune) -> Bool {
        guard Self.active === self, paused else { return false }
        wanted = back.channel
        reopen = nil
        paused = false
        tuned = back
        previewing = back.channel
        channel = back.channel
        failed = false
        hasPicture = engine?.hasFirstFrameReadyForDisplay ?? false
        startKeepAlive(back.tune.sessionID)
        log.info("guide preview: \(back.channel.name) back from full screen as it plays")
        return true
    }

    /// The guide went away, or something else takes the engine: stop and free the source.
    func stop(pausing: Bool = true) {
        paused = pausing
        previewing = nil
        if !pausing { reopen = nil }
        tuneTask?.cancel()
        release()
    }

    private func resume() {
        guard paused, Self.active === self else { return }
        paused = false
        if let reopen {
            self.reopen = nil
            _ = select(reopen)
        }
    }

    private func tune(_ next: LiveChannel) async {
        guard let engine else { return }
        release()
        channel = next
        failed = false
        log.info("guide preview: \(next.name)")
        do {
            var rememberedHLS = false
            if let scope = await LiveHLSPreference.scope(for: next) {
                rememberedHLS = LiveHLSPreference.prefersHLS(scope)
            }
            let start = try await APIClient.shared.startLive(next, programTitle: nil, forceHLS: rememberedHLS)
            guard !Task.isCancelled, wanted?.id == next.id, !paused else {
                if let id = start.sessionID { await APIClient.shared.stopLiveSession(id) }
                return
            }
            tuned = LivePreviewTune(channel: next, tune: start, rememberedHLS: rememberedHLS)
            startKeepAlive(start.sessionID)
            let offset = AudioOffsetStore.shared.offset(for: AudioOffsetStore.Key.live(next.id))
            let options = LivePlayerViewController.liveLoadOptions(
                EnginePlayerViewController.baseLoadOptions(matchContent: false, audioOffsetMs: offset),
                remoteHLS: start.sessionID != nil,
                timeshiftWindow: start.sessionID == nil ? LivePlayerViewController.timeshiftWindowSeconds : nil)
            _ = try await engine.load(url: start.url, options: options)
            guard !Task.isCancelled, tuned?.channel.id == next.id else { return }
            engine.play()
        } catch is CancellationError {
        } catch {
            guard wanted?.id == next.id else { return }
            log.error("guide preview failed: \(error.localizedDescription)")
            failed = true
        }
    }

    private func gaveUp(_ reason: String) {
        log.notice("guide preview stream ended: \(reason)")
        release()
        failed = true
    }

    /// Stops the engine and the server session, if the preview holds them.
    private func release() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        hasPicture = false
        channel = nil
        guard let tuned else { return }
        self.tuned = nil
        engine?.stop()
        if let id = tuned.tune.sessionID { Task { await APIClient.shared.stopLiveSession(id) } }
    }

    private func startKeepAlive(_ sessionID: String?) {
        keepAliveTimer?.invalidate()
        guard let sessionID else { return }
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { await APIClient.shared.keepLiveSessionAlive(sessionID) }
        }
    }
}

/// The preview's picture, in place of the info panel's logo: the channel's logo until the
/// first frame, and again if it won't play.
struct LiveGuidePreviewView: View {
    @ObservedObject var preview: LiveGuidePreview
    let channel: LiveChannel?
    @AppStorage(LiveGuidePreview.largeKey) private var large = false
    @AppStorage(LiveGuidePreview.largestKey) private var largest = false

    static func size(large: Bool, largest: Bool) -> CGSize {
        largest ? CGSize(width: 768, height: 432) : large ? CGSize(width: 512, height: 288) : CGSize(width: 320, height: 180)
    }
    /// The guide's info panel height around the picture.
    static func panelHeight(large: Bool, largest: Bool) -> CGFloat { largest ? 444 : large ? 300 : 190 }

    var body: some View {
        ZStack {
            Color(white: 0.08)
            if preview.ownsEngine, let engine = preview.engine {
                AetherPlayerSurface(engine: engine)
            }
            // The logo only until a picture is up, or when it won't play.
            if let channel, !preview.hasPicture || preview.failed {
                ChannelLogo(channel: channel, size: CGSize(width: 200, height: 100), font: .title3, namesChannel: false)
            }
        }
        .frame(width: Self.size(large: large, largest: largest).width, height: Self.size(large: large, largest: largest).height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
extension EnvironmentValues {
    /// The guide's preview, when it is on: Select on a cell goes to it first.
    @Entry var liveGuidePreview: LiveGuidePreview?
}
#endif
