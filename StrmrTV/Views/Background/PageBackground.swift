import SwiftUI

/// Behind every page: the chosen colour, and with Background Blur on the ambient artwork
/// blurred under that colour, as the source pickers draw theirs. Blurred once per image
/// (`Backdrop`), never live over the full screen.
struct PageBackground: View {
    @ObservedObject private var store = PageBackgroundStore.shared
    @ObservedObject private var ambient = AmbientArt.shared

    var body: some View {
        ZStack {
            store.color
            if store.blur {
                Backdrop(url: ambient.url, fade: 0.6, blurred: true, base: store.color, feedsAmbient: false)
                    .overlay(store.color.opacity(0.72))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: store.blur)
        .animation(.easeInOut(duration: 0.35), value: store.pageColor)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Reports `raw` as the ambient artwork while this view has focus.
    func feedsAmbientArt(_ raw: String?, focused: Bool) -> some View {
        onChange(of: focused) { _, now in if now { AmbientArt.shared.show(raw) } }
    }
}
