import UIKit

/// While a button's menu (the player's Audio, Subtitles, Settings) animates closed, focus
/// stays on its cells in a container straight under the window, outside the player, so a
/// Menu pressed then reaches no handler and the system leaves the app. The buttons report
/// the close here and `UnfocusedMenuGuard` drops Menu until focus is back on the button.
@MainActor
final class MenuCloseGate {
    static let shared = MenuCloseGate()

    private var closingUntil: Date?

    var isClosing: Bool { closingUntil.map { $0 > Date() } ?? false }

    /// A menu began closing; `animator` is the one its dismissal runs on.
    func menuWillClose(_ animator: UIContextMenuInteractionAnimating?) {
        closingUntil = Date().addingTimeInterval(1.5) // cap, should the completion never run
        animator?.addCompletion { [weak self] in
            // Focus lands back on the button just after the animation ends.
            self?.closingUntil = Date().addingTimeInterval(0.3)
        }
    }
}
