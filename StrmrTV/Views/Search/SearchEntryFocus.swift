import SwiftUI
import UIKit

/// Where Down from the top tab bar lands on Search: on the search field's keyboard, or back
/// on the card (or button) in the results that Menu or Up left for the tabs.
///
/// Left to itself UIKit takes whatever sits closest under the tab. With the Linear keyboard
/// that is the keyboard, even after Menu on a poster; with the Grid keyboard, at the left
/// with the results beside it, it is a poster, never the field. A focus guide across the
/// screen just under the tab bar catches the move instead. It is on only while the tab bar
/// has focus, so Up from the page passes through it.
///
/// Goes inside the `.searchable` content: the search controller is found up from there.
struct SearchEntryFocus: UIViewRepresentable {
    /// A new query brings new results, so the card is forgotten.
    let query: String

    func makeUIView(context: Context) -> ProbeView { ProbeView() }
    func updateUIView(_ view: ProbeView, context: Context) { view.query = query }

    /// In the window only while Search is the tab shown with nothing pushed over it, so
    /// leaving the page takes the guide away and forgets the card.
    final class ProbeView: UIView {
        var query = "" { didSet { if query != oldValue { forget() } } }
        /// New each time the page appears: one that has been taken out and put back catches nothing.
        private var guide = UIFocusGuide()
        private weak var searchController: UISearchController?
        /// The search keyboard. The search controller alone can lead to its results instead.
        private weak var keyboard: UIView?
        private var keyboardLookup: Task<Void, Never>?
        /// The item in the results to go back to.
        private weak var card: (any UIFocusItem)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            remove()
            if let window { install(in: window) }
        }

        private func install(in window: UIWindow) {
            searchController = ancestor(UISearchController.self)
            guard let tabs = ancestor(UITabBarController.self), let root = tabs.view else { return }
            guide = UIFocusGuide()
            root.addLayoutGuide(guide)
            NSLayoutConstraint.activate([
                guide.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                guide.topAnchor.constraint(equalTo: tabs.tabBar.bottomAnchor),
                guide.heightAnchor.constraint(equalToConstant: 10),
            ])
            aim(from: UIFocusSystem.focusSystem(for: window)?.focusedItem)
            NotificationCenter.default.addObserver(
                self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification, object: nil)
        }

        private func remove() {
            NotificationCenter.default.removeObserver(self)
            keyboardLookup?.cancel()
            card = nil
            guide.owningView?.removeLayoutGuide(guide)
        }

        private func forget() {
            card = nil
            if guide.isEnabled { aim() }
        }

        @objc private func focusMoved(_ note: Notification) {
            guard let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return }
            let next = context.nextFocusedItem
            if let previous = context.previouslyFocusedItem, isResult(previous), !isResult(next) {
                // With the Grid keyboard, Menu on a card goes to the keyboard first and to the
                // tabs on the next press; only a move there by direction leaves the card behind.
                card = isTab(next) || context.focusHeading.isEmpty ? previous : nil
            } else if next != nil, !isTab(next), !context.focusHeading.isEmpty {
                card = nil
            }
            aim(from: next)
        }

        private func aim(from focused: (any UIFocusItem)?) {
            guide.isEnabled = isTab(focused)
            if guide.isEnabled { aim() }
        }

        private func aim() {
            if keyboard?.window == nil { keyboard = findKeyboard() }
            if keyboard == nil { lookAgain() }
            let targets: [(any UIFocusEnvironment)?] = [card, keyboard ?? searchController]
            guide.preferredFocusEnvironments = targets.compactMap { $0 }
        }

        /// The keyboard is added a moment after the page.
        private func lookAgain() {
            keyboardLookup?.cancel()
            keyboardLookup = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, guide.isEnabled else { return }
                aim()
            }
        }

        /// The first thing in the search controller that takes focus and isn't in its results.
        private func findKeyboard() -> UIView? {
            guard let searchController, let root = searchController.viewIfLoaded, root.window != nil else { return nil }
            let results = searchController.searchResultsController?.viewIfLoaded
            func search(_ view: UIView) -> UIView? {
                if view === results { return nil }
                if view.canBecomeFocused { return view }
                for subview in view.subviews { if let found = search(subview) { return found } }
                return nil
            }
            return search(root)
        }

        private func isTab(_ item: (any UIFocusItem)?) -> Bool { reaches(item) { $0 is UITabBar } }

        private func isResult(_ item: (any UIFocusItem)?) -> Bool {
            guard let results = searchController?.searchResultsController else { return false }
            return reaches(item) { $0 === results }
        }

        /// SwiftUI's focus items aren't all views, so this walks focus environments, not superviews.
        private func reaches(_ item: (any UIFocusItem)?, _ match: (any UIFocusEnvironment) -> Bool) -> Bool {
            var environment: (any UIFocusEnvironment)? = item
            while let current = environment {
                if match(current) { return true }
                environment = current.parentFocusEnvironment
            }
            return false
        }

        private func ancestor<T: UIResponder>(_ type: T.Type) -> T? {
            var responder = next
            while let current = responder {
                if let match = current as? T { return match }
                responder = current.next
            }
            return nil
        }
    }
}
