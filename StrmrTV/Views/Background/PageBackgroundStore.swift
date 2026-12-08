import Combine
import SwiftUI

/// Settings › Appearance › Background: the colour behind every page, the same seven as the
/// Android TV app. This device's choice over the profile's `display.appearance.backgroundColor`
/// (the nearest of these); Graphite, the system's page grey, when neither says.
enum PageColor: String, CaseIterable, Identifiable {
    case graphite, slate, midnight, navy, plum, forest, black

    var id: String { rawValue }

    var hex: String {
        switch self {
        case .graphite: "#1C1C1C"
        case .slate: "#1E2228"
        case .midnight: "#0D0F12"
        case .navy: "#111A2B"
        case .plum: "#1D1422"
        case .forest: "#111C16"
        case .black: "#000000"
        }
    }

    var color: Color { Color(hex: hex) ?? .black }

    var label: String {
        switch self {
        case .graphite: String(localized: "Graphite")
        case .slate: String(localized: "Slate")
        case .midnight: String(localized: "Midnight")
        case .navy: String(localized: "Navy")
        case .plum: String(localized: "Plum")
        case .forest: String(localized: "Forest")
        case .black: String(localized: "Black")
        }
    }

    /// The colour nearest `#RRGGBB` (a name is accepted too); nil when unreadable. Pure, for tests.
    static func nearest(_ raw: String?) -> PageColor? {
        guard let text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if let named = PageColor(rawValue: text.lowercased()) { return named }
        guard let rgb = rgb(text) else { return nil }
        return allCases.min { distance($0, rgb) < distance($1, rgb) }
    }

    private static func rgb(_ hex: String) -> (Int, Int, Int)? {
        let s = hex.replacingOccurrences(of: "#", with: "")
        guard s.count == 6, let v = Int(s, radix: 16) else { return nil }
        return ((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)
    }

    private static func distance(_ color: PageColor, _ rgb: (Int, Int, Int)) -> Int {
        guard let c = Self.rgb(color.hex) else { return .max }
        let dr = c.0 - rgb.0, dg = c.1 - rgb.1, db = c.2 - rgb.2
        return dr * dr + dg * dg + db * db
    }
}

/// The page colour and Background Blur (device only, off by default).
@MainActor
final class PageBackgroundStore: ObservableObject {
    static let shared = PageBackgroundStore()

    @Published var colorOverride: PageColor? {
        didSet { ServerOverride.store(colorOverride?.rawValue, defaults, Self.colorKey) }
    }
    @Published var blur: Bool { didSet { defaults.set(blur, forKey: Self.blurKey) } }

    var serverColor: PageColor? { PageColor.nearest(ProfileUISettingsStore.shared.values.backgroundColor) }
    var pageColor: PageColor { colorOverride ?? serverColor ?? .graphite }
    var color: Color { pageColor.color }

    private let defaults = UserDefaults.standard
    private static let colorKey = "strmrtv.pageBackground"
    private static let blurKey = "strmrtv.pageBackgroundBlur"
    private var observation: AnyCancellable?

    private init() {
        colorOverride = defaults.string(forKey: Self.colorKey).flatMap(PageColor.init(rawValue:))
        blur = defaults.bool(forKey: Self.blurKey)
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in self?.colorOverride = nil })
    }
}

/// The artwork behind every page with Background Blur on: the backdrop of the title last
/// focused or shown, kept while a page has none of its own (Settings). Settles briefly so a
/// fast swipe along a row doesn't load one full-screen image per card.
@MainActor
final class AmbientArt: ObservableObject {
    static let shared = AmbientArt()

    @Published private(set) var url: URL?
    private var pending: Task<Void, Never>?

    func show(_ raw: String?) { show(Artwork.url(raw)) }

    func show(_ next: URL?) {
        guard let next, next != url else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.url = next
        }
    }
}
