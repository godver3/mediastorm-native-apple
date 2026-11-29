import AetherEngine
import AVKit
import UIKit

/// Opens a past (or airing) guide programme from the provider's catch-up over whatever is on screen.
@MainActor
enum CatchupPlayback {
    static func play(_ channel: LiveChannel, program: EPGProgram) {
        #if os(tvOS)
        LiveGuidePreview.active?.stop()
        #endif
        let coordinator = PlaybackCoordinator.shared
        guard coordinator.resolving == nil, let engine = coordinator.sharedEngine else { return }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is EnginePlayerViewController) else { return }
        top.present(CatchupPlayerViewController(engine: engine, channel: channel, program: program), animated: true)
    }
}

/// A programme replayed from the provider's archive (catch-up) over AetherEngine, from its start,
/// with no resume or watch state (as recordings play). On tvOS it shows the same transport as
/// every other player (`SoftwareTransportHUD`); its row has Audio Offset.
///
/// The server turns the programme into the provider's archive URL (`GET /api/live/catchup`), which
/// plays as a file through `/api/video/stream`: providers serve the archive whole, with a length
/// and byte ranges (an Xtream timeshift is one TS file for the programme), so AVKit's scrubber
/// seeks it like any VOD. A programme still airing replays up to the moment it was opened.
final class CatchupPlayerViewController: EnginePlayerViewController {
    let channel: LiveChannel
    let program: EPGProgram
    private var loadTask: Task<Void, Never>?
    private var didFinish = false
    private var lastPosition: Double = 0
    private lazy var cover = LiveLoadingCover(channel: channel, program: program)
    private lazy var softwareHUD = SoftwareTransportHUD(title: program.title, subtitle: channel.name)
    private var scrubTarget: Double?
    private var scrubCommit: DispatchWorkItem?

    init(engine: AetherEngine, channel: LiveChannel, program: EPGProgram) {
        self.channel = channel
        self.program = program
        super.init(engine: engine, logCategory: "catchup-player")
        audioOffsetKey = AudioOffsetStore.Key.live(channel.id)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Self.fill(cover, in: view)
        view.addSubview(cover)
        bindEngine()
        setInfoPanel(title: program.title, subtitle: channel.name, description: program.description)
        installStreamInfo(file: nil, source: StreamSource.joined([String(localized: "Catch-up"), channel.name]))
        installAudioOffsetMenu()
        #if os(tvOS)
        installTransportHUD(softwareHUD, below: cover)
        #endif
    }

    override var transportHUD: SoftwareTransportHUD? { softwareHUD }

    /// The transport bar's (and the software route's HUD's) one menu: Audio Offset.
    private func installAudioOffsetMenu() {
        let menu = audioOffsetMenu { [weak self] in self?.installAudioOffsetMenu() }
        transportBarCustomMenuItems = [menu]
        softwareHUD.setMenus([menu])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard loadTask == nil, !didFinish else { return }
        matchContent = view.window?.displayCriteriaMatchingEnabled ?? false
        open()
    }

    private func open() {
        log.notice("replaying \(channel.name): \(program.title) from \(program.start.ISO8601Format())")
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let api = APIClient.shared
                let archive = try await api.liveCatchup(channel, program: program, offset: 0)
                try Task.checkCancellation()
                log.info("archive from \(archive.offsetSeconds)s for \(archive.durationSeconds)s")
                let url = api.catchupStreamURL(archive, channel: channel, program: program)
                _ = try await engine.load(url: url, startPosition: 0, options: baseLoadOptions())
                cover.isHidden = true
                if ownsTransport { softwareHUD.flash() }
                log.info("opened, duration \(Int(engine.duration))s")
                engine.play()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                fail(error.localizedDescription)
            }
        }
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
                if time > 0 { lastPosition = time }
                guard ownsTransport else { return }
                softwareHUD.update(position: scrubTarget ?? time, duration: engine.duration,
                                   paused: engine.state == .paused)
            }
            .store(in: &cancellables)
        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                switch state {
                case .ended:
                    self?.log.notice("replay ended at \(Int(self?.lastPosition ?? 0))s")
                    self?.dismiss(animated: true)
                case let .error(message): self?.fail(message)
                default: break
                }
            }
            .store(in: &cancellables)
    }

    // MARK: Transport

    /// tvOS keeps its HUD on both routes; iOS shows it only on the software route (no AVPlayer,
    /// so no AVKit chrome).
    private func setSoftwareSurface(mounted: Bool) {
        guard mountSoftwareSurface(mounted) else { return }
        #if os(iOS)
        if mounted, softwareHUD.superview == nil {
            Self.fill(softwareHUD, in: view)
            view.addSubview(softwareHUD)
            softwareHUD.flash()
        } else if !mounted {
            softwareHUD.removeFromSuperview()
        }
        #endif
    }

    override func streamInfoDidChange(_ info: StreamInfo) {
        softwareHUD.setDetails(info.summary)
    }

    /// Select / Play-Pause toggle, Left / Right seek 10 s, Up / Down the row and the Info card
    /// (`handleTransportNavigation`), Menu closes what is open, then the player.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presentedViewController == nil else { return }
        guard ownsTransport, let press = presses.first else { return super.pressesBegan(presses, with: event) }
        let hud = softwareHUD
        switch press.type {
        case .playPause: engine.togglePlayPause()
        case .select:
            guard !hud.rowFocused else { return } // a focused row button takes Select itself
            engine.togglePlayPause()
        case .leftArrow, .rightArrow:
            guard !hud.rowFocused, !handleTransportNavigation(press.type) else { return }
            beginHeldSeek(direction: press.type == .leftArrow ? -1 : 1)
        case .upArrow, .downArrow:
            _ = handleTransportNavigation(press.type)
            return
        case .menu:
            // An open layer is closed by the base class's Menu recognizer.
            if !softwareHUDHasOpenLayer { dismiss(animated: true) }
            return
        default: return super.pressesBegan(presses, with: event)
        }
        hud.flash()
    }

    override func transportSeek(by delta: Double) { seek(by: delta) }

    /// A run of presses is one seek, sent once the presses pause.
    private func seek(by delta: Double) {
        let target = min(max(0, (scrubTarget ?? lastPosition) + delta), max(0, engine.duration - 1))
        scrubTarget = target
        softwareHUD.update(position: target, duration: engine.duration, paused: engine.state == .paused)
        scrubCommit?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let target = scrubTarget else { return }
            Task {
                await self.engine.seek(to: target)
                self.scrubTarget = nil
            }
        }
        scrubCommit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    // MARK: Lifecycle

    private func fail(_ message: String) {
        guard !didFinish else { return }
        log.error("catch-up playback failed: \(message)")
        PlaybackCoordinator.shared.errorMessage = message
        dismiss(animated: true)
    }

    override func finish() {
        guard !didFinish else { return }
        didFinish = true
        log.notice("player closed at \(Int(lastPosition))s")
        loadTask?.cancel()
        scrubCommit?.cancel()
        cancellables.removeAll()
        settingsHider.stop()
        player = nil
        setSoftwareSurface(mounted: false)
        engine.stop()
        PlaybackCoordinator.shared.playerDidClose()
    }
}
