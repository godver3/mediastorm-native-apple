#if os(tvOS)
import UIKit

/// Menu pressed while a button's menu (the player's Audio, Subtitles, Settings) is still
/// animating closed leaves the app: focus is nowhere until the menu is gone, so no view or
/// recognizer sees the press and the system takes it. `UnfocusedMenuGuard` can't catch it
/// (the window's recognizers never get it either), so the app drops it before dispatch.
@MainActor
final class MenuCloseGate {
    static let shared = MenuCloseGate()

    private var closingUntil: Date?
    /// Presses that began while closing; their later phases are dropped too.
    private var dropped: Set<ObjectIdentifier> = []

    /// A menu began closing; `animator` is the one its dismissal runs on.
    func menuWillClose(_ animator: UIContextMenuInteractionAnimating?) {
        closingUntil = Date().addingTimeInterval(1.5) // cap, should the completion never run
        animator?.addCompletion { [weak self] in
            // Focus lands back on the button just after the animation ends.
            self?.closingUntil = Date().addingTimeInterval(0.3)
        }
    }

    /// Whether `event` is a Menu press to drop.
    func shouldDrop(_ event: UIEvent) -> Bool {
        guard let event = event as? UIPressesEvent else { return false }
        var drop = false
        for press in event.allPresses where press.type == .menu {
            let id = ObjectIdentifier(press)
            if press.phase == .began, let closingUntil, closingUntil > Date() {
                dropped.insert(id)
                AppLog(category: "navigation").debug("Menu while a menu is closing: dropped")
            }
            if dropped.contains(id) {
                drop = true
                if press.phase == .ended || press.phase == .cancelled { dropped.remove(id) }
            }
        }
        return drop
    }
}

/// The app's UIApplication (`NSPrincipalClass` in the tvOS Info.plist), for `MenuCloseGate`.
@objc(StrmrApplication)
final class StrmrApplication: UIApplication {
    override func sendEvent(_ event: UIEvent) {
        if MenuCloseGate.shared.shouldDrop(event) { return }
        super.sendEvent(event)
    }
}
#endif
