import UIKit
import XCTest
@testable import StrmrTV

/// The player opens over a page that is still closing (a source picked by hand that resolves
/// before its picker has gone), instead of UIKit dropping it.
@MainActor
final class PlayerPresentationTests: XCTestCase {
    private var window: UIWindow!
    private var root: UIViewController { window.rootViewController! }

    override func setUp() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
    }

    override func tearDown() async throws {
        root.dismiss(animated: false)
        window.isHidden = true
        window = nil
    }

    private func topmost() -> UIViewController {
        var top = root
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    private func open(on page: UIViewController) async -> UIViewController {
        let opened = UIViewController()
        await withCheckedContinuation { done in page.present(opened, animated: false) { done.resume() } }
        return opened
    }

    private func present(_ player: UIViewController) async throws {
        let shown = expectation(description: "player on screen")
        try await PlaybackCoordinator.presentWhenSettled(player, top: { self.topmost() }) { shown.fulfill() }
        await fulfillment(of: [shown], timeout: 5)
    }

    func testPresentsOverAClosingPicker() async throws {
        let picker = await open(on: root)
        let player = UIViewController()
        picker.dismiss(animated: true)
        XCTAssertTrue(picker.isBeingDismissed)
        try await present(player)
        XCTAssertIdentical(player.presentingViewController, root)
    }

    func testWaitsForPagesClosingOneAfterTheOther() async throws {
        let picker = await open(on: root)
        let tracks = await open(on: picker)
        let player = UIViewController()
        tracks.dismiss(animated: true) {
            // The picker is the settled top page here, until it closes too.
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                picker.dismiss(animated: true)
            }
        }
        try await present(player)
        XCTAssertIdentical(player.presentingViewController, root)
    }

    func testFailsInsteadOfWaitingForever() async {
        do {
            try await PlaybackCoordinator.presentWhenSettled(UIViewController(), timeout: 0.3,
                                                             top: { UIViewController() }) { XCTFail("not on screen") }
            XCTFail("presented on a page outside the window")
        } catch { XCTAssertFalse(error is CancellationError) }
    }

    func testCancellingStopsTheWait() async {
        let player = UIViewController()
        let wait = Task { try await PlaybackCoordinator.presentWhenSettled(player, top: { nil }) {} }
        wait.cancel()
        do {
            try await wait.value
            XCTFail("presented after cancelling")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}
