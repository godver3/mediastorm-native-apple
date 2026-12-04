import Combine
import SwiftUI

/// How large titles' logos are drawn, against their usual size.
enum LogoScale: Int, CaseIterable, Identifiable, Sendable {
    case p25 = 25, p50 = 50, p75 = 75, p100 = 100, p125 = 125, p150 = 150

    var id: Int { rawValue }
    var label: String { "\(rawValue)%" }
    var factor: CGFloat { CGFloat(rawValue) / 100 }

    /// The size nearest a profile factor (`clientUI.homeLogoScale`, 0.5–1.5).
    init?(profileFactor factor: Double?) {
        guard let factor, factor.isFinite, factor > 0 else { return nil }
        self = Self.allCases.min { abs($0.factor - factor) < abs($1.factor - factor) } ?? .p100
    }
}

/// Where a title logo is drawn, each with its own Title Logo Size.
enum LogoPlace: Sendable {
    /// Focused Title Info and the Top Carousel.
    case home
    /// The details page header.
    case details
}

/// Settings › Home › Title Logo Size: scales the title logos on Home (Focused Title Info
/// and Top Carousel) and, separately, on details pages. This device's overrides (nil
/// follows the profile's `clientUI.homeLogoScale` / `detailsLogoScale`); 100% when neither says.
@MainActor
final class LogoSettingsStore: ObservableObject {
    static let shared = LogoSettingsStore()

    @Published var homeOverride: LogoScale? {
        didSet { ServerOverride.store(homeOverride?.rawValue, defaults, Self.key) }
    }

    @Published var detailsOverride: LogoScale? {
        didSet { ServerOverride.store(detailsOverride?.rawValue, defaults, Self.detailsKey) }
    }

    var serverScale: LogoScale { LogoScale(profileFactor: ProfileUISettingsStore.shared.ui.homeLogoScale) ?? .p100 }
    var serverDetailsScale: LogoScale {
        LogoScale(profileFactor: ProfileUISettingsStore.shared.ui.detailsLogoScale) ?? serverScale
    }

    var scale: LogoScale {
        get { homeOverride ?? serverScale }
        set { homeOverride = newValue }
    }

    var detailsScale: LogoScale {
        get { detailsOverride ?? serverDetailsScale }
        set { detailsOverride = newValue }
    }

    func scale(for place: LogoPlace) -> LogoScale {
        switch place {
        case .home: scale
        case .details: detailsScale
        }
    }

    private let defaults = UserDefaults.standard
    /// The Home size; before details had its own, it sized both.
    private static let key = "strmrtv.logoScale"
    private static let detailsKey = "strmrtv.detailsLogoScale"
    private var observation: AnyCancellable?

    private init() {
        let home = LogoScale(rawValue: defaults.integer(forKey: Self.key))
        _homeOverride = Published(initialValue: home)
        // Unset: keeps the size the shared setting gave details pages.
        _detailsOverride = Published(initialValue: LogoScale(rawValue: defaults.integer(forKey: Self.detailsKey)) ?? home)
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in
                                                                self?.homeOverride = nil
                                                                self?.detailsOverride = nil
                                                            })
    }
}
