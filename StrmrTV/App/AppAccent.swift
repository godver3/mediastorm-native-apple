import Combine
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The app's accent: the profile's `display.appearance.accentColor` ("#RRGGBB"), else the
/// brand amber the web app and Android use. Applied at the root (`appAccent()`), so tints,
/// `Color.accentColor` and, on iPhone, UIKit's window tint (tab bar, alerts, sheets) follow
/// it. On Apple TV it colours what already used the accent; the white focus treatment stays.
enum AppAccent {
    static let defaultHex = "#F5B400"

    /// The colour for a profile value; an empty or malformed one falls back to the default.
    static func color(_ hex: String?) -> Color {
        hex.flatMap { Color(hex: $0) } ?? Color(hex: defaultHex)!
    }

    #if os(iOS)
    /// The current accent for UIKit views drawn outside SwiftUI's environment.
    @MainActor static var uiColor: UIColor {
        UIColor(color(ProfileUISettingsStore.shared.values.accentColor))
    }
    #endif
}

/// Applies the active profile's accent and follows its changes.
private struct AppAccentModifier: ViewModifier {
    @ObservedObject private var profile = ProfileUISettingsStore.shared

    func body(content: Content) -> some View {
        let accent = AppAccent.color(profile.values.accentColor)
        content
            .tint(accent)
            .accentColor(accent)
            #if os(iOS)
            .onAppear { Self.applyToWindows(accent) }
            .onChange(of: profile.values.accentColor) { _, hex in Self.applyToWindows(AppAccent.color(hex)) }
            #endif
    }

    #if os(iOS)
    @MainActor private static func applyToWindows(_ accent: Color) {
        let tint = UIColor(accent)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.tintColor = tint }
        }
    }
    #endif
}

extension View {
    /// The profile's accent colour (`AppAccent`) for everything under this view.
    func appAccent() -> some View { modifier(AppAccentModifier()) }
}
