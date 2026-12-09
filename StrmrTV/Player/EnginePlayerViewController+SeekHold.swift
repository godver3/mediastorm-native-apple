#if os(tvOS)
import UIKit

/// Fast-forward and rewind on the app's transport, as AVKit's bar does them: a press of Left or
/// Right seeks 10 s, holding it keeps seeking with steps that grow the longer it is held, and a
/// swipe on the touch surface scrubs. Each player says what a seek is (`transportSeek(by:)`);
/// a run of steps is still one seek, since every player commits once the steps pause.
extension EnginePlayerViewController {
    /// A single press's step, and how long a press is held before it repeats.
    static let seekHoldStep: Double = 10
    private static let seekHoldDelay: TimeInterval = 0.45
    private static let seekHoldInterval: TimeInterval = 0.15

    /// The step for the `repeats`-th repeat of a held press: 10 s, then 30 s, 1 min, 2 min
    /// (as Android TV's `ScrubState`).
    static func seekHoldStep(repeats: Int) -> Double {
        switch repeats {
        case ..<12: 10
        case ..<30: 30
        case ..<55: 60
        default: 120
        }
    }

    /// Seeks one step in `direction` (-1 or 1) now and keeps seeking while the press is held,
    /// until `endHeldSeek` (the press ends).
    func beginHeldSeek(direction: Double) {
        endHeldSeek()
        transportSeek(by: direction * Self.seekHoldStep)
        var repeats = 0
        let timer = Timer(timeInterval: Self.seekHoldInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.transportSeek(by: direction * Self.seekHoldStep(repeats: repeats))
                self.transportHUD?.flash()
                repeats += 1
            }
        }
        timer.fireDate = Date().addingTimeInterval(Self.seekHoldDelay)
        RunLoop.main.add(timer, forMode: .common)
        seekHoldTimer = timer
    }

    func endHeldSeek() {
        seekHoldTimer?.invalidate()
        seekHoldTimer = nil
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .leftArrow || $0.type == .rightArrow }) { endHeldSeek() }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .leftArrow || $0.type == .rightArrow }) { endHeldSeek() }
        super.pressesCancelled(presses, with: event)
    }

    // MARK: Touch-surface scrubbing

    /// Adds the swipe-to-scrub recognizer. Idempotent.
    func installSwipeScrub() {
        guard swipeScrub == nil else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipeScrub(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.cancelsTouchesInView = false
        view.addGestureRecognizer(pan)
        swipeScrub = pan
    }

    /// A swipe across the whole surface moves a quarter of the title (2 to 30 min).
    private var swipeScrubSpan: Double {
        let duration = engine.duration
        return duration > 0 ? min(max(duration / 4, 120), 1800) : 300
    }

    @objc private func handleSwipeScrub(_ pan: UIPanGestureRecognizer) {
        // The focus engine owns swipes while a row button or the panel is up, or a page is over us.
        guard ownsTransport, allowsSwipeScrub, presentedViewController == nil, let hud = transportHUD,
              hud.superview != nil, !hud.wantsFocus, !hud.isInfoShowing else {
            swipeScrubCarry = 0
            swipeScrubEngaged = false
            return
        }
        switch pan.state {
        case .began:
            swipeScrubCarry = 0
            // As AVKit: a swipe only scrubs a bar that is already up; touching wakes it.
            swipeScrubEngaged = hud.isShowing ? nil : false
            if !hud.isShowing { hud.flash() }
        case .changed:
            let width = max(view.bounds.width, 1)
            if swipeScrubEngaged == nil {
                // Resting or grabbing the remote drifts a little, and an up/down swipe drifts
                // sideways: only a deliberate, mostly horizontal swipe scrubs.
                let total = pan.translation(in: view)
                if abs(total.y) > width * 0.08, abs(total.y) > abs(total.x) {
                    swipeScrubEngaged = false
                } else if abs(total.x) > width * 0.12, abs(total.x) > 2 * abs(total.y) {
                    swipeScrubEngaged = true
                    pan.setTranslation(.zero, in: view)
                }
                return
            }
            guard swipeScrubEngaged == true else { return }
            swipeScrubCarry += pan.translation(in: view).x / width * swipeScrubSpan
            pan.setTranslation(.zero, in: view)
            // Whole seconds only, so tiny finger drift doesn't keep the seek from committing.
            guard abs(swipeScrubCarry) >= 1 else { return }
            let step = swipeScrubCarry.rounded(.towardZero)
            swipeScrubCarry -= step
            transportSeek(by: step)
            hud.flash()
        default:
            swipeScrubCarry = 0
            swipeScrubEngaged = nil
        }
    }
}
#else
import UIKit

/// iOS has no held-press repeat: an arrow press (hardware keyboard) seeks one 10 s step.
extension EnginePlayerViewController {
    func beginHeldSeek(direction: Double) { transportSeek(by: direction * 10) }
}
#endif
