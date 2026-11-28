import SwiftUI
import UIKit

/// The channel drawer (tvOS): the Live page's categories and channels over the playing channel,
/// as the Expo TV drawer has them. Picking a channel tunes it in place (`switchChannel`);
/// picking a category changes the Live page's filter, so channel up / down follows it too.
extension LivePlayerViewController {
    var channelDrawerItems: [UIMenuElement] {
        #if os(tvOS)
        [UIAction(title: String(localized: "Channels"), image: UIImage(systemName: "list.bullet")) {
            [weak self] _ in self?.openChannelDrawer()
        }]
        #else
        []
        #endif
    }

    #if os(tvOS)
    func openChannelDrawer() {
        guard presentedViewController == nil, let store = LiveLineup.active else { return }
        log.info("channel drawer opened")
        weak var page: UIViewController?
        let drawer = LiveChannelDrawer(
            playingID: channel.id,
            onPick: { [weak self] picked in
                page?.dismiss(animated: true)
                self?.log.notice("channel drawer: \(picked.name)")
                self?.switchChannel(to: picked, program: store.current(picked))
            },
            onClose: { page?.dismiss(animated: true) })
        let host = UIHostingController(rootView: drawer.environmentObject(store))
        page = host
        host.modalPresentationStyle = .overFullScreen
        host.view.backgroundColor = .clear
        // The bar would show through the drawer's scrim.
        transportHUD?.hide()
        present(host, animated: true)
    }
    #endif
}
