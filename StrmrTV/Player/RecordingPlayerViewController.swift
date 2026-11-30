import AetherEngine
import AVKit
import UIKit

/// Opens a Live TV recording over whatever is on screen.
@MainActor
enum RecordingPlayback {
    static func play(_ recording: Recording) {
        let coordinator = PlaybackCoordinator.shared
        guard coordinator.resolving == nil, let engine = coordinator.sharedEngine else { return }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is EnginePlayerViewController) else { return }
        top.present(RecordingPlayerViewController(engine: engine, recording: recording), animated: true)
    }
}

/// A Live TV recording in the stock tvOS player over AetherEngine, from the start, with no
/// resume or watch state (the Expo player opens recordings with progress tracking off).
///
/// A finished recording plays its file (`/api/live/recordings/{id}/stream`) as any VOD file.
/// One still recording plays an HLS session over the growing file: an EVENT playlist listing
/// every segment from 0, which AVPlayer reloads by itself, so the timeline grows under a
/// normal scrubber; about 20 s after the last write the server ends the playlist and it plays
/// to the true end. AVKit draws an open-ended playlist as a live stream (a LIVE pill and wall
/// clock times), so a growing recording gets the app's own transport readout instead: position
/// over the recorded length, which grows as it plays. The session is kept alive every 20 s (which also says whether the server
/// still follows the file) and stopped on close. If playback reaches an end while the server
/// still follows the file (a source stall over 20 s ended the playlist early), a new session
/// resumes where playback was.
///
/// A finished recording's commercial breaks (comskip) get Skip Commercial while they play, or
/// are jumped over by themselves when the profile has commercial auto-skip on.
final class RecordingPlayerViewController: EnginePlayerViewController {
    let recording: Recording
    let growing: Bool
    private var loadTask: Task<Void, Never>?
    private(set) var didFinish = false
    private(set) var lastPosition: Double = 0
    #if os(iOS)
    /// The phone's touch controls (`RecordingPlayer+Mobile`): the transport while the player owns
    /// it, and the menu row over AVKit's chrome otherwise.
    lazy var mobileControls = MobilePlayerControls(title: recording.displayTitle, subtitle: recording.channelName)
    lazy var mobileChromeTracker = MobileChromeVisibility(root: view, controls: mobileControls)
    override var hasTouchTransport: Bool { true }
    #else
    lazy var softwareHUD = SoftwareTransportHUD(title: recording.displayTitle, subtitle: recording.channelName)
    private lazy var recBadge = RecordingBadge()
    #endif

    // The growing recording's HLS session.
    private var sessionID: String?
    private var keepAliveTimer: Timer?
    /// The server's last word on whether it still follows the file.
    private var serverGrowing = true
    /// A session is loading (and seeking to its start): its clock is not the viewer's position.
    private var opening = false
    /// Fresh sessions opened after an early end; bounded so a dead source can't loop.
    private var resumes = 0
    private static let resumeBudget = 3
    var scrubTarget: Double?
    private var scrubCommit: DispatchWorkItem?
    /// Seek previews for a finished recording (`RecordingPlayer+Thumbnails`).
    lazy var thumbnails = PlaybackThumbnails(path: "recording:\(recording.id)", request: nil)
    var thumbnailsStarted = false
    var previewIndex: Int?

    /// Commercial breaks (`RecordingPlayer+Commercials`).
    let commercialBreaks = CommercialBreaks()

    /// Shown while the server still follows the recording.
    static let recBadgeText = String(localized: "● REC")

    init(engine: AetherEngine, recording: Recording) {
        self.recording = recording
        growing = recording.status == .running || recording.status == .starting
        super.init(engine: engine, logCategory: "recording-player")
        audioOffsetKey = AudioOffsetStore.Key.recording(recording.id)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        bindEngine()
        setInfoPanel(title: recording.displayTitle, subtitle: recording.channelName, description: recording.description)
        installStreamInfo(file: nil, source: StreamSource.joined([String(localized: "Recording"), recording.channelName]))
        #if os(iOS)
        installMobileRecordingControls()
        #else
        installAudioOffsetMenu()
        if growing {
            Self.fill(recBadge, in: overlayHost)
            overlayHost.addSubview(recBadge)
        }
        installTransportHUD(softwareHUD)
        softwareHUD.flash()
        #endif
    }

    #if os(tvOS)
    override var transportHUD: SoftwareTransportHUD? { softwareHUD }
    #endif

    #if !os(iOS)
    /// The transport bar's (and the growing recording's HUD's) one menu: Audio Offset.
    private func installAudioOffsetMenu() {
        let menu = audioOffsetMenu { [weak self] in self?.installAudioOffsetMenu() }
        transportBarCustomMenuItems = [menu]
        softwareHUD.setMenus([menu])
    }
    #endif

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard loadTask == nil, !didFinish else { return }
        matchContent = view.window?.displayCriteriaMatchingEnabled ?? false
        log.notice("playing recording \(recording.id) (\(recording.status.rawValue)\(growing ? ", growing hls" : ""))")
        open(at: 0)
    }

    /// The file for a finished recording; for a growing one a new HLS session (any old one stopped).
    private func open(at position: Double) {
        loadTask?.cancel()
        opening = true
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                var options = baseLoadOptions()
                let url: URL
                if growing {
                    endSession()
                    let session = try await APIClient.shared.startRecordingHLS(recording)
                    try Task.checkCancellation()
                    sessionID = session.sessionID
                    serverGrowing = true
                    startKeepAlive()
                    url = session.url
                    // The server's playlist straight to AVPlayer, as a seekable programme (not live):
                    // AVPlayer reloads an EVENT playlist itself and keeps every segment seekable.
                    options.nativeRemoteHLS = true
                } else {
                    url = APIClient.shared.recordingStreamURL(recording)
                }
                _ = try await engine.load(url: url, startPosition: position, options: options)
                // An EVENT playlist starts at its live edge unless told otherwise.
                if growing, position > 0 { try await waitForPlaylist(toReach: position) }
                if growing, abs(engine.clock.currentTime - position) > 5 { await seekPlayback(to: position) }
                opening = false
                log.info("opened at \(Int(position))s, duration \(Int(engine.duration))s")
                engine.play()
                loadCommercials()
                #if os(tvOS)
                startThumbnails()
                #endif
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                fail(error.localizedDescription)
            }
        }
    }

    // MARK: Session

    private func startKeepAlive() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepAlive() }
        }
    }

    private func keepAlive() {
        guard let id = sessionID else { return }
        let paused = engine.state == .paused, buffering = engine.isBuffering, time = lastPosition
        Task { [weak self] in
            guard let growing = await APIClient.shared.keepRecordingHLSAlive(id, time: time, paused: paused,
                                                                            buffering: buffering),
                  let self, sessionID == id else { return }
            if growing != serverGrowing { log.info("server growing: \(growing)") }
            serverGrowing = growing
            #if os(iOS)
            mobileControls.transport.setBadge(growing ? Self.recBadgeText : nil)
            #else
            recBadge.isHidden = !growing
            #endif
        }
    }

    private func endSession() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        guard let id = sessionID else { return }
        sessionID = nil
        Task { await APIClient.shared.stopLiveSession(id) }
    }

    // MARK: Engine binding

    private func bindEngine() {
        engine.$videoRoute
            .receive(on: DispatchQueue.main)
            .sink { [weak self] route in self?.setSoftwareSurface(mounted: route == .software) }
            .store(in: &cancellables)
        engine.clock.$currentTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                guard let self else { return }
                if time > 0, !opening {
                    lastPosition = time
                    updateCommercial(at: time)
                }
                guard ownsTransport else { return }
                updateTransport(position: scrubTarget ?? time)
            }
            .store(in: &cancellables)
        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                switch state {
                case .ended: self?.reachedEnd()
                case let .error(message): self?.fail(message)
                default: break
                }
            }
            .store(in: &cancellables)
    }

    /// The end of the programme, unless the server still follows the file (the playlist ended
    /// early on a long source stall): then a new session picks up where playback was.
    /// The server is asked afresh: its last keepalive may predate the playlist's end by 20 s.
    private func reachedEnd() {
        guard !didFinish, !opening else { return }
        guard growing, resumes < Self.resumeBudget, let id = sessionID else { return endPlayback() }
        let position = lastPosition
        Task { [weak self] in
            let following = await APIClient.shared.keepRecordingHLSAlive(id, time: position, paused: false,
                                                                         buffering: false)
            guard let self, !didFinish else { return }
            guard following == true else { return endPlayback() }
            resumes += 1
            log.notice("playlist ended while the server still follows the file: new session at \(Int(position))s")
            open(at: position)
        }
    }

    private func endPlayback() {
        log.notice("recording ended at \(Int(lastPosition))s")
        dismiss(animated: true)
    }

    /// The app's readout and remote handling replace AVKit's: always on tvOS, and on iOS on the
    /// software route (no AVPlayer) and for a growing recording (AVKit would show it as live).
    override var ownsTransport: Bool { growing || super.ownsTransport }

    /// The length to scrub over: for a growing recording, as far as the playlist reaches so far.
    var transportDuration: Double {
        let seekableEnd = player?.currentItem?.seekableTimeRanges.last.map { CMTimeRangeGetEnd($0.timeRangeValue).seconds } ?? 0
        return max(engine.duration, seekableEnd.isFinite ? seekableEnd : 0)
    }

    private func setSoftwareSurface(mounted: Bool) {
        guard mountSoftwareSurface(mounted) else { return }
        if growing { showsPlaybackControls = false }
        #if os(iOS)
        mobileSoftwareSurfaceChanged()
        #endif
    }

    /// The readout at `position`: the phone's controls or the TV's HUD.
    private func updateTransport(position: Double) {
        #if os(iOS)
        mobileControls.update(position: position, duration: transportDuration, paused: engine.state == .paused)
        #else
        softwareHUD.update(position: position, duration: transportDuration, paused: engine.state == .paused)
        #endif
    }

    #if os(tvOS)
    override func closeSoftwareHUDLayer() {
        if softwareHUD.isActionFocused, dismissCommercialAction() { return }
        super.closeSoftwareHUDLayer()
    }

    override func streamInfoDidChange(_ info: StreamInfo) {
        softwareHUD.setDetails(info.summary)
    }

    /// Select / Play-Pause toggle, Left / Right seek 10 s, Up / Down the row and the Info card
    /// (`handleTransportNavigation`), Menu closes what is open, then the player.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard ownsTransport, let press = presses.first else {
            // Menu hides AVKit's Skip Commercial but leaves the action set: drop it for this break.
            if presses.contains(where: { $0.type == .menu }) { _ = dismissCommercialAction() }
            return super.pressesBegan(presses, with: event)
        }
        guard presentedViewController == nil else { return }
        let hud = softwareHUD
        switch press.type {
        // A focused Skip Commercial or row button takes Select itself.
        case .select where hud.isActionFocused || hud.rowFocused: return
        case .select, .playPause: engine.togglePlayPause()
        case .leftArrow, .rightArrow:
            guard !hud.rowFocused, !handleTransportNavigation(press.type) else { return }
            beginHeldSeek(direction: press.type == .leftArrow ? -1 : 1)
        case .upArrow, .downArrow:
            _ = handleTransportNavigation(press.type)
            return
        case .menu:
            // An open layer (Skip Commercial, the row, the Info card, the bar) is closed by the base class's Menu recognizer.
            if !softwareHUDHasOpenLayer { dismiss(animated: true) }
            return
        default: return super.pressesBegan(presses, with: event)
        }
        softwareHUD.flash()
    }
    #else
    override func streamInfoDidChange(_ info: StreamInfo) {
        mobileControls.setDetails(info.summary)
    }
    #endif

    override func transportSeek(by delta: Double) { seek(by: delta) }

    /// A run of presses is one seek: the target moves with each press (and the readout with it),
    /// and the seek goes out once the presses pause.
    func seek(by delta: Double) {
        let target = min(max(0, (scrubTarget ?? lastPosition) + delta), max(0, transportDuration - 1))
        scrubTarget = target
        updateTransport(position: target)
        #if os(tvOS)
        showPreview(at: target)
        #endif
        scrubCommit?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let target = scrubTarget else { return }
            log.info("seek to \(Int(target))s of \(Int(transportDuration))s")
            Task {
                await self.seekPlayback(to: target)
                self.scrubTarget = nil
                #if os(tvOS)
                try? await Task.sleep(for: .seconds(1))
                if self.scrubTarget == nil { self.hidePreview() }
                #endif
            }
        }
        scrubCommit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// A new session's playlist starts short and catches up quickly (the server copies, not
    /// encodes): wait, up to 30 s, for it to reach where playback resumes.
    private func waitForPlaylist(toReach position: Double) async throws {
        for _ in 0..<60 where transportDuration < position + 2 {
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    /// The engine clamps a seek to its duration, which an open-ended playlist doesn't have (0), so
    /// a growing recording's seeks go to AVPlayer, which seeks within the playlist so far.
    func seekPlayback(to seconds: Double) async {
        guard growing, let avPlayer = player ?? engine.currentAVPlayer else { return await engine.seek(to: seconds) }
        await avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero,
                            toleranceAfter: .zero)
    }

    // MARK: Lifecycle

    private func fail(_ message: String) {
        guard !didFinish else { return }
        log.error("recording playback failed: \(message)")
        PlaybackCoordinator.shared.errorMessage = message
        dismiss(animated: true)
    }

    override func finish() {
        guard !didFinish else { return }
        didFinish = true
        log.notice("player closed at \(Int(lastPosition))s")
        loadTask?.cancel()
        scrubCommit?.cancel()
        thumbnails.cancel()
        #if os(iOS)
        mobileChromeTracker.stop()
        #endif
        endSession()
        cancellables.removeAll()
        settingsHider.stop()
        player = nil
        setSoftwareSurface(mounted: false)
        engine.stop()
        PlaybackCoordinator.shared.playerDidClose()
    }
}
