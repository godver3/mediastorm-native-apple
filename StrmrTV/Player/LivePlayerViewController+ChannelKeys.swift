import UIKit

/// Settings › Playback › Up/Down Changes Channel (`LiveChannelKeysStore`). With it on, Up / Down
/// step the channel whether or not the bar is up (the Info card aside), and the row drops its
/// Channel − / + buttons (the cover shows each channel; `+ChannelStep` tunes the one a run of
/// taps ends on). Select or Left / Right open the bar on the row, and the seek bar is reached only through the row's Seek
/// button, after which Left / Right scrub as usual and Up goes back to the row.
extension LivePlayerViewController {
    var channelKeysOn: Bool {
        #if os(tvOS)
        LiveChannelKeysStore.shared.enabled && LiveLineup.active?.visibleChannels.isEmpty == false
        #else
        false
        #endif
    }

    /// A swipe scrubs only once Seek has handed the bar Left / Right.
    override var allowsSwipeScrub: Bool { !channelKeysOn || scrub.seeking }

    /// Seek, after the channel buttons, where the bar can move (catch-up or a timeshift window).
    var channelKeysSeekItems: [UIMenuElement] {
        guard channelKeysOn, hasCatchupBar || timeshifting else { return [] }
        return [UIAction(title: String(localized: "Seek"), image: UIImage(systemName: "slider.horizontal.3")) {
            [weak self] _ in self?.startChannelKeysSeek()
        }]
    }

    private func startChannelKeysSeek() {
        scrub.seeking = true
        hud.releaseRow()
        hud.flash()
    }

    /// The remote with channel keys on; nil leaves the press to the bar as usual.
    func handleChannelKeysPress(_ press: UIPress.PressType) -> Bool? {
        guard channelKeysOn else { return nil }
        if !hud.isShowing { scrub.seeking = false }
        if scrub.seeking {
            guard press == .upArrow else { return nil }
            if scrub.target != nil { commitScrub() }
            scrub.seeking = false
            hud.focusRow()
            return true
        }
        switch press {
        case .upArrow, .downArrow:
            if hud.isInfoShowing {
                hud.focusRow() // closes the card
            } else {
                // The row up or not: Up / Down are the channel keys (Info is the row's button).
                stepChannel(by: press == .upArrow ? 1 : -1)
            }
            return true
        case .leftArrow, .rightArrow:
            // The card's tabs keep Left / Right.
            if hud.isInfoShowing { return nil }
            if !hud.rowFocused { hud.focusRow() }
            return true
        case .select:
            if !hud.rowFocused, !hud.isActionFocused { hud.focusRow() }
            return true
        default:
            return nil
        }
    }
}
