import UIKit

/// What is on screen: whether a player is up, for screens and background work.
extension PlaybackCoordinator {
    /// Presents `player` on the topmost page once that page can take it. A source picked by hand
    /// often resolves (a cached release) before its picker has finished closing, and UIKit
    /// silently drops a presentation on a page that is leaving: neither the player nor
    /// `completion` would ever come, leaving the loading art on "Starting…".
    static func presentWhenSettled(_ player: UIViewController, timeout: TimeInterval = 5,
                                   top: @MainActor () -> UIViewController? = { topViewController() },
                                   completion: @escaping () -> Void) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        // Nothing closing: present right away. Otherwise pages may close one after the other
        // (tracks, then the picker), so the one left must hold for a few checks.
        var checksLeft = 1
        while Date() < deadline {
            if let presenter = top(), canPresent(on: presenter) {
                checksLeft -= 1
                if checksLeft <= 0 {
                    presenter.present(player, animated: true, completion: completion)
                    // Set as soon as UIKit accepts the presentation; a refused one is tried again.
                    if player.presentingViewController != nil { return }
                }
            } else {
                checksLeft = 4
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        AppLog(category: "player").error("player not presented: no page took it within \(Int(timeout))s")
        throw APIError.notReady(String(localized: "The player couldn't be opened. Try again."))
    }

    /// On screen, and neither arriving nor leaving.
    private static func canPresent(on page: UIViewController) -> Bool {
        page.viewIfLoaded?.window != nil && !page.isBeingDismissed && !page.isBeingPresented
    }

    /// The full-screen player is up (nothing SwiftUI can present over it).
    var isPresentingPlayer: Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let current = vc {
            if current is PlayerViewController { return true }
            vc = current.presentedViewController
        }
        return false
    }

    /// A stream is resolving or a player (VOD or live) is up: no background speed tests.
    var isBusy: Bool {
        resolving != nil || Self.topViewController().map { top in
            var vc: UIViewController? = top
            while let current = vc {
                if current is EnginePlayerViewController { return true }
                vc = current.presentingViewController
            }
            return false
        } ?? false
    }
}
