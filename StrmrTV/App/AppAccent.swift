import Combine
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The app's accent: the profile's `display.appearance.accentColor` ("#RRGGBB"), else a soft
/// grey (#C7CAD6), the same default as Android. Applied at the root (`appAccent()`), so tints,
/// `Color.accentColor` and, on iPhone, UIKit's window tint (tab bar, alerts, sheets) follow
/// it. On Apple TV it colours what already used the accent; the white focus treatment stays.
enum AppAccent {
    static let defaultHex = "#C7CAD6"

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
        #if os(iOS)
        let accent = AppAccent.color(profile.values.accentColor)
        // iPhone: UIKit's window tint only (tab bar selection, alerts, sheets, controls and
        // Color.accentColor resolve to it). A SwiftUI root .tint would also tint the glass
        // toolbar buttons, which are chrome and stay neutral.
        content
            .onAppear { Self.applyToWindows(accent) }
            .onChange(of: profile.values.accentColor) { _, hex in Self.applyToWindows(AppAccent.color(hex)) }
        #else
        // Apple TV: no root tint. tvOS fills menus and bordered buttons with the tint and
        // draws their label in it too, which blanked them; accent uses read Color.appAccent.
        content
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

extension Color {
    /// The active profile's accent (`AppAccent`), for selected / active content.
    @MainActor static var appAccent: Color { AppAccent.color(ProfileUISettingsStore.shared.values.accentColor) }
}

extension View {
    /// The profile's accent colour (`AppAccent`) for everything under this view.
    func appAccent() -> some View { modifier(AppAccentModifier()) }
}
