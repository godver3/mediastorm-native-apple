import UIKit

/// Channel up / down (`LiveLineup`). The player stays and retunes in place: the cover shows the
/// next channel at once, and the tune waits a moment so a run of presses opens only the channel
/// it ends on (the server limits how fast a client may start live sessions). The controls stay
/// the ones the player opened with (`openedWithCatchup`), so nothing moves under the finger.
extension LivePlayerViewController {
    static let channelStepSettle: TimeInterval = 0.6

    /// Channel − / + first in the TV bar's row, as the Expo TV HUD has them: they lead the row
    /// so captions appearing later never move them, and focus stays on them across steps.
    var channelStepItems: [UIMenuElement] {
        guard LiveLineup.active?.visibleChannels.isEmpty == false else { return [] }
        // Up/Down Changes Channel: the remote's Up / Down are the channel buttons.
        if channelKeysOn { return channelDrawerItems }
        return [
            UIAction(title: String(localized: "Channel −"), image: UIImage(systemName: "chevron.down")) {
                [weak self] _ in self?.stepChannel(by: -1)
            },
            UIAction(title: String(localized: "Channel +"), image: UIImage(systemName: "chevron.up")) {
                [weak self] _ in self?.stepChannel(by: 1)
            },
        ] + channelDrawerItems
    }

    /// A remote's channel keys. Up / down stay with the bar (its row and Info panel).
    func handleChannelStepPress(_ presses: Set<UIPress>) -> Bool {
        guard presentedViewController == nil, let press = presses.first?.type else { return false }
        switch press {
        case .pageUp: stepChannel(by: 1)
        case .pageDown: stepChannel(by: -1)
        default: return false
        }
        return true
    }

    func stepChannel(by offset: Int) {
        guard !didFinish, let (next, airing) = LiveLineup.neighbour(of: channel, offset: offset) else { return }
        log.notice("channel \(offset > 0 ? "up" : "down"): \(next.name)")
        switchChannel(to: next, program: airing)
    }

    /// Tunes `next` in place (channel up / down, the channel drawer).
    func switchChannel(to next: LiveChannel, program airing: EPGProgram?) {
        guard !didFinish, next.id != channel.id || inCatchupArchive else { return }
        hasSteppedChannel = true
        failoverTask?.cancel()
        catchupTask?.cancel()
        catchupScheduleTask?.cancel()
        catchupArchive = nil
        catchupPrograms = []
        channel = next
        program = airing
        recorder.setChannel(next)
        #if os(tvOS)
        LiveGuidePreview.active?.playerMoved(to: next)
        #endif
        retuneCount = 0
        lastTune = nil
        hlsMode = .asConfigured
        stremioFailover = StremioFailover()
        cover.setChannel(next, program: airing)
        cover.show(note: nil)
        // A failed channel had brought the bar over the cover; the next one tunes under it again.
        if let hud = transportHUD, hud.superview === view { view.insertSubview(hud, belowSubview: cover) }
        #if os(iOS)
        mobileControls.transport.setTitle(next.name, subtitle: airing?.title)
        #endif
        setInfoPanel(title: airing?.title ?? next.name, subtitle: airing == nil ? nil : next.name,
                     description: LiveLineup.infoDescription(next, program: airing))
        installStreamInfo(file: nil, source: StreamSource.joined([String(localized: "Live TV"), next.name]))
        engine.stop()
        startCatchupSchedule()
        refreshProgrammeBar()
        refreshProgrammeRow()
        tune(after: Self.channelStepSettle)
    }
}
