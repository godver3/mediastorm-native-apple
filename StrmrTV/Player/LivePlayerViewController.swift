import AetherEngine
import AVKit
import UIKit

extension Notification.Name {
    /// A live player was closed, back to the guide or grid under it.
    static let livePlayerClosed = Notification.Name("strmr.livePlayerClosed")
}

/// Opens a live channel over whatever is on screen.
@MainActor
enum LivePlayback {
    static func play(_ channel: LiveChannel, program: EPGProgram?) {
        // The guide's preview hands over its stream when it is this channel's (`+GuidePreview`).
        #if os(tvOS)
        let adopted = LiveGuidePreview.active?.handOff(to: channel)
        #else
        let adopted: LivePreviewTune? = nil
        #endif
        let coordinator = PlaybackCoordinator.shared
        guard coordinator.resolving == nil, let engine = coordinator.sharedEngine else { return }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is LivePlayerViewController) else { return }
        top.present(LivePlayerViewController(engine: engine, channel: channel, program: program, adopting: adopted),
                    animated: true)
    }
}

/// A live channel in the stock tvOS player over AetherEngine. The server opens the channel
/// (`/api/live/hls/start`) as a direct stream, which the engine demuxes, or an HLS session,
/// which AVPlayer plays directly and which is kept alive every ten seconds and stopped on
/// close. When the engine gives up on the source (`liveSourceReset`, or an end of stream)
/// the channel is re-opened, at most three times, twenty seconds apart. A direct stream that
/// fails before its first frame is opened once more as HLS (`+HLSFallback`). A Stremio channel
/// that still fails moves on to its next stream (`+StremioFailover`). Every tune uses
/// the fast live join, and a buffer that runs dry refills in place (`makeLoadOptions`).
///
/// Captions: see `LivePlayerViewController+Captions.swift`. Pause and rewind (a 30-minute
/// window the engine keeps on the device): `+Timeshift`. Rewinding further on a channel with
/// provider catch-up plays its archive (`+Catchup`).
final class LivePlayerViewController: EnginePlayerViewController {
    /// Its `stremioStreamIndex` moves on under Stremio failover.
    var channel: LiveChannel
    /// Both move on with channel up / down (`+ChannelStep`).
    var program: EPGProgram?
    let api = APIClient.shared

    var loadTask: Task<Void, Never>?
    var sessionID: String?
    /// The HLS session's playlist, which multiscreen takes over with the session (`addScreen`).
    var playlistURL: URL?
    var keepAliveTimer: Timer?
    /// The stream this tune plays, for handing it back to the guide preview (`+GuidePreview`).
    var tunedURL: URL?
    /// The guide preview's stream, adopted instead of tuning (`+GuidePreview`).
    var adopted: LivePreviewTune?
    var didFinish = false
    /// Channel up / down has been used: a failing channel no longer closes the player.
    var hasSteppedChannel = false
    /// The opening channel has provider catch-up: the controls are the programme bar (`+ProgrammeBar`).
    let openedWithCatchup: Bool

    var retuneCount = 0
    var lastTune: Date?
    private static let retuneBudget = 3
    private static let retuneSpacing: TimeInterval = 20
    /// A retune that has played this long has recovered: the budget is restored, so it limits
    /// a channel that keeps failing, not one that drops out now and then over a long session.
    private static let retuneRecovery: TimeInterval = 120
    private var retuneRecoveryTimer: Timer?

    // The direct → HLS fallback (`+HLSFallback`).
    var hlsMode = HLSMode.asConfigured
    /// This tune is a direct stream, and has shown a frame.
    var tuneIsDirect = false
    var tunePlayed = false
    var hlsProofTimer: Timer?
    var hlsProofStalled = false
    /// A direct stream of this channel's source has played on this device (`LiveHLSPreference`).
    var directWorkedForSource = false
    var directStartTimer: Timer?

    // Stremio failover (`+StremioFailover`).
    var stremioFailover = StremioFailover()
    var failoverTask: Task<Void, Never>?

    lazy var cover = LiveLoadingCover(channel: channel, program: program)
    private lazy var telemetry = LivePlaybackTelemetry(engine: engine, log: log)
    private lazy var outageResync = LiveOutageResync(engine: engine, log: log)
    private lazy var watchReporter = LiveWatchReporter { [weak self] in
        guard let self, !self.didFinish else { return nil }
        if case .playing = self.engine.state { return (self.channel, true) }
        return (self.channel, false)
    }

    // Captions.
    var subtitleTracks: [TrackInfo] = []
    /// The selected track: an engine track id, `Self.serverCaptionsID`, or nil for off.
    var activeSubtitle: Int?
    /// The menu's last pick this session, re-applied after a retune when it is offered again.
    var pickedSubtitle: Int?
    var captionsWanted = LiveCaptionPreference.isOn
    var serverCaptions: ServerLiveCaptions?
    var serverCaptionClock: Timer?
    // Timeshift (`+Timeshift`).
    /// This tune's rewind window in seconds, nil when it plays live only.
    var timeshiftWindow: Double?
    var playPauseSwallow: UITapGestureRecognizer?
    lazy var timeshiftStatus = LiveTimeshiftStatusView()
    // Catch-up (`+Catchup`).
    var catchupPrograms: [EPGProgram] = []
    var catchupArchive: LiveCatchupArchive?
    var catchupTask: Task<Void, Never>?
    var catchupScheduleTask: Task<Void, Never>?
    lazy var scrub = LiveProgrammeScrub(channel: channel)
    lazy var recorder = LiveChannelRecorder(channel: channel) // `+Record`
    lazy var recordStatus = SubtitleStatusToast(symbol: "record.circle")
    #if os(iOS)
    // The phone's menu row over AVKit's chrome (`LivePlayer+Cast`).
    lazy var mobileControls = MobilePlayerControls(title: channel.name, subtitle: program?.title)
    lazy var mobileChromeTracker = MobileChromeVisibility(root: view, controls: mobileControls)
    /// A catch-up channel's touch transport has its own close button (`+ProgrammeBarMobile`).
    override var hasTouchTransport: Bool { usesProgrammeBar }
    #endif

    /// The programme bar is the transport (`+ProgrammeBar`); its focus goes through the base class.
    override var transportHUD: SoftwareTransportHUD? { usesProgrammeBar ? scrub.hud : nil }

    /// The menu entry for the server's captions; clear of every engine id.
    static let serverCaptionsID = -608

    init(engine: AetherEngine, channel: LiveChannel, program: EPGProgram?, adopting: LivePreviewTune? = nil) {
        self.channel = channel
        adopted = adopting
        self.program = program
        openedWithCatchup = channel.catchupWindow != nil
        super.init(engine: engine, logCategory: "live")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Live without timeshift: no seeking, and play / pause do nothing. AVKit's bar stays for
        // its HUD. A tune with a timeshift window lifts both (`applyTimeshiftMode`).
        requiresLinearPlayback = true
        let swallow = UITapGestureRecognizer(target: nil, action: nil)
        swallow.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        // Presses only: with the default touch types it also took the touch-surface taps that
        // bring up AVKit's controls.
        swallow.allowedTouchTypes = []
        view.addGestureRecognizer(swallow)
        playPauseSwallow = swallow
        installTimeshiftStatus()
        startCatchupSchedule()
        Self.fill(cover, in: view)
        view.addSubview(cover)
        applyAdoptedTune()
        installProgrammeBar()
        #if os(iOS)
        installMobileLiveControls()
        cover.onClose = { [weak self] in self?.dismiss(animated: true) }
        #endif
        startRecorder()
        bindEngine()
        telemetry.onDistress = { [weak self] in self?.noteHLSProofDistress($0) }
        telemetry.start()
        outageResync.start()
        setInfoPanel(title: program?.title ?? channel.name, subtitle: program == nil ? nil : channel.name,
                     description: LiveLineup.infoDescription(channel, program: program))
        installStreamInfo(file: nil, source: StreamSource.joined([String(localized: "Live TV"), channel.name]))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard loadTask == nil, !didFinish else { return }
        matchContent = view.window?.displayCriteriaMatchingEnabled ?? false
        if adopted != nil { finishAdoption() } else { tune() }
        watchReporter.start()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { watchReporter.stop() }
        // The guide underneath moves its window back to now (`LiveGuideView.snapToNow`) and its
        // focus to the channel this closed on (channel up / down may have moved off the opened one).
        if isBeingDismissed { NotificationCenter.default.post(name: .livePlayerClosed, object: channel) }
    }

    // MARK: Tuning

    /// `delay`: time for the old stream's provider connection to close first.
    func tune(after delay: TimeInterval = 0) {
        // The channel's remembered offset (a retune of the same channel keeps the current one).
        audioOffsetKey = AudioOffsetStore.Key.live(channel.id)
        lastTune = Date()
        tuneIsDirect = false
        tunePlayed = false
        hlsProofTimer?.invalidate()
        directStartTimer?.invalidate()
        retuneRecoveryTimer?.invalidate()
        outageResync.reset()
        cover.isHidden = false
        // The new session starts with no subtitle; the pick is re-applied once it is offered.
        activeSubtitle = nil
        rebuildSubtitleMenu()
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                endSession()
                if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                let forceHLS = await hlsForTune()
                let start = try await api.startLive(channel, programTitle: program?.title, forceHLS: forceHLS)
                try Task.checkCancellation()
                let (url, sessionID) = (start.url, start.sessionID)
                if channel.hasStremioSources {
                    stremioFailover.noteTuned(index: start.stremioStreamIndex ?? channel.stremioStreamIndex,
                                              available: start.stremioStreamIndexes)
                }
                self.sessionID = sessionID
                tunedURL = url
                tuneIsDirect = sessionID == nil
                // A direct stream's window the engine keeps on the device; an HLS session's is
                // the server's, when it keeps one.
                timeshiftWindow = sessionID == nil ? Self.timeshiftWindowSeconds : start.sessionTimeshiftSeconds
                applyTimeshiftMode()
                playlistURL = sessionID == nil ? nil : url
                startKeepAlive()
                startServerCaptions()
                log.notice("tuning \(self.channel.name) (\(sessionID == nil ? "direct" : "hls session"))")
                startDirectDeadline()
                _ = try await engine.load(url: url, options: makeLoadOptions(remoteHLS: sessionID != nil))
                engine.play()
            } catch is CancellationError {
                // A newer tune or the close replaced this one.
            } catch {
                if (error as? APIError)?.isPlaybackStopped == true { stoppedByAdmin(); return }
                guard !Task.isCancelled, !fallBackToHLS(error.localizedDescription) else { return }
                failOrFailOver(error.localizedDescription)
            }
        }
    }

    /// The source died under the engine: open the channel again, within the budget.
    private func retune(_ reason: String) {
        guard !didFinish, !fallBackToHLS(reason) else { return }
        let tooSoon = lastTune.map { Date().timeIntervalSince($0) < Self.retuneSpacing } ?? false
        guard retuneCount < Self.retuneBudget, !tooSoon else {
            log.error("retune exhausted after \(self.retuneCount) (\(reason))")
            failOrFailOver(String(localized: "The channel keeps dropping out. Try it again in a moment."))
            return
        }
        retuneCount += 1
        log.notice("retune \(self.retuneCount): \(reason)")
        tune()
    }

    private func startRetuneRecovery() {
        retuneRecoveryTimer?.invalidate()
        guard retuneCount > 0 else { return }
        retuneRecoveryTimer = Timer.scheduledTimer(withTimeInterval: Self.retuneRecovery, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.didFinish, case .playing = self.engine.state else { return }
                self.log.info("retune budget restored after \(Int(Self.retuneRecovery)) s of playback")
                self.retuneCount = 0
            }
        }
    }

    func startKeepAlive() {
        keepAliveTimer?.invalidate()
        guard sessionID != nil else { return }
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let id = self?.sessionID else { return }
                Task { await APIClient.shared.keepLiveSessionAlive(id) }
            }
        }
    }

    func endSession() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        stopServerCaptions()
        playlistURL = nil
        guard let id = sessionID else { return }
        sessionID = nil
        Task { await APIClient.shared.stopLiveSession(id) }
    }

    // MARK: Engine binding

    private func bindEngine() {
        engine.$videoRoute
            .receive(on: DispatchQueue.main)
            .sink { [weak self] route in
                self?.log.info("route \(route.rawValue)")
                self?.setSoftwareSurface(mounted: route == .software)
                if UserDefaults.standard.bool(forKey: "StrmrTmpNoControls"), route != .none { self?.showsPlaybackControls = false } // TMP-REPRO
            }
            .store(in: &cancellables)
        // The first frame, not `.playing`: the native path reports playing before the item is ready.
        engine.$hasFirstFrameReadyForDisplay
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ready in
                guard ready, let self else { return }
                hideCover()
                if inCatchupArchive { catchupArchive?.started = true; return }
                log.info("first frame (route \(self.engine.videoRoute.rawValue))")
                tunePlayed = true
                directStartTimer?.invalidate()
                startRetuneRecovery()
                noteDirectPlayed()
                startHLSProof()
            }
            .store(in: &cancellables)
        engine.$subtitleTracks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tracks in
                guard let self else { return }
                if tracks.map(\.id) != subtitleTracks.map(\.id) {
                    log.info("subtitle tracks: " + tracks.map { "\($0.id) \($0.codec) \($0.language ?? "und")" }
                        .joined(separator: ", "))
                }
                subtitleTracks = tracks
                if let active = activeSubtitle, active != Self.serverCaptionsID,
                   !tracks.contains(where: { $0.id == active }) {
                    activeSubtitle = nil
                }
                applyCaptionPick()
                rebuildSubtitleMenu()
            }
            .store(in: &cancellables)
        engine.$subtitleCues
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                guard let self, activeSubtitle != Self.serverCaptionsID else { return }
                subtitleOverlay.setCues(cues)
            }
            .store(in: &cancellables)
        engine.clock.$sourceTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                guard let self, activeSubtitle != Self.serverCaptionsID, subtitleOverlay.superview != nil else { return }
                subtitleOverlay.update(sourceTime: time)
            }
            .store(in: &cancellables)
        engine.liveSourceReset
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in if self?.inCatchupArchive == false { self?.retune("live source reset") } }
            .store(in: &cancellables)
        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                // Delivered a turn late: one the engine has already left (a failed direct
                // stream's error after the HLS fallback restarted it) is stale.
                guard let self, self.engine.state == state else { return }
                switch state {
                case .paused:
                    // Without timeshift, anything that still pauses a live channel (a remote
                    // command, AVKit) resumes it.
                    guard !self.didFinish, !self.pausable,
                          UIApplication.shared.applicationState == .active else { return }
                    self.engine.play()
                case .ended:
                    if self.inCatchupArchive { self.catchupEnded() } else { self.retune("end of stream") }
                case let .error(message):
                    if self.inCatchupArchive {
                        self.log.error("catch-up archive error: \(message); back to live")
                        self.catchupGoLive()
                        return
                    }
                    guard !self.fallBackToHLS(message) else { return }
                    self.failOrFailOver(message)
                default: break
                }
            }
            .store(in: &cancellables)
    }

    private func setSoftwareSurface(mounted: Bool) {
        guard mountSoftwareSurface(mounted) else { return }
        if mounted { installProgrammeBar() } else { removeSoftwareLiveBar() }
        if usesProgrammeBar { showsPlaybackControls = false }
        mountSubtitleOverlay()
        updateTimeshiftStatus()
    }

    /// The bar's Info card shows the stream lines AVKit's Stream tab would.
    override func streamInfoDidChange(_ info: StreamInfo) {
        #if os(tvOS)
        scrub.hud.setDetails(info.summary)
        #endif
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        // A page over the player (the channel drawer) passes up presses it leaves unhandled:
        // they are not the player's (arrows would seek the timeshift, Up jump to live).
        guard presentedViewController == nil else { return }
        // Without AVKit's chrome Menu has to close the player itself, once the HUD has nothing
        // open (an open layer is closed by the base class's Menu recognizer).
        if ownsTransport, presses.contains(where: { $0.type == .menu }) {
            if !softwareHUDHasOpenLayer { dismiss(animated: true) }
            return
        }
        if handleProgrammeBarPress(presses) { return }
        // Nor is there a transport bar for the Subtitles menu: Select opens it instead.
        if ownsTransport, presses.contains(where: { $0.type == .select }), !subtitleChoices.isEmpty {
            presentSubtitlePicker()
            return
        }
        if handleTimeshiftPress(presses) { return }
        if handleChannelStepPress(presses) { return }
        if presses.contains(where: { $0.type == .playPause }), !pausable { return }
        super.pressesBegan(presses, with: event)
    }

    // MARK: Multiscreen

    /// The transport bar's Add Screen: this channel becomes multiscreen's first screen. An HLS
    /// session is handed over as it is (its keepalive stops here, but it is not stopped, and
    /// the teardown below no longer knows it); a direct stream ends and is opened again as HLS.
    func addScreen() {
        guard !didFinish else { return }
        let entry: MultiscreenEntry
        if let id = sessionID, let url = playlistURL {
            keepAliveTimer?.invalidate()
            keepAliveTimer = nil
            sessionID = nil
            playlistURL = nil
            entry = .session(channel, url: url, sessionID: id)
            log.notice("multiscreen: handing the hls session over")
        } else {
            entry = .tune(channel)
            log.notice("multiscreen: retuning as hls")
        }
        loadTask?.cancel()
        let presenter = presentingViewController
        dismiss(animated: true) {
            MultiscreenPresenter.open(entry, over: presenter)
        }
    }

    // MARK: Lifecycle

    func fail(_ message: String) {
        guard !didFinish else { return }
        // Surfing: a channel that won't play says so on its cover and the player stays, so the
        // next channel is a press away (`+ChannelStep`).
        if hasSteppedChannel {
            log.error("live channel failed after a step: \(message)")
            loadTask?.cancel()
            engine.stop()
            endSession()
            cover.isHidden = false
            cover.show(failure: message)
            #if os(tvOS)
            // The bar over the cover, so Channel − / + can be seen and reached.
            if let hud = transportHUD { view.bringSubviewToFront(hud); flashProgrammeBar() }
            #endif
            return
        }
        log.error("live playback failed: \(message)")
        PlaybackCoordinator.shared.errorMessage = message
        dismiss(animated: true)
    }

    override func finish() {
        guard !didFinish else { return }
        watchReporter.stop()
        didFinish = true
        loadTask?.cancel()
        failoverTask?.cancel()
        catchupTask?.cancel()
        catchupScheduleTask?.cancel()
        stopProgrammeBar()
        recorder.stop()
        hlsProofTimer?.invalidate()
        directStartTimer?.invalidate()
        retuneRecoveryTimer?.invalidate()
        cancellables.removeAll()
        telemetry.stop()
        outageResync.stop()
        #if os(iOS)
        mobileChromeTracker.stop()
        #endif
        settingsHider.stop()
        player = nil
        setSoftwareSurface(mounted: false)
        if !handBackToPreview() {
            engine.stop()
            endSession()
        }
        PlaybackCoordinator.shared.playerDidClose()
    }
}
