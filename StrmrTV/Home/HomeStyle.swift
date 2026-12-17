import Combine
import SwiftUI

/// How Home is laid out: two independent choices. Top Carousel puts a carousel of one row's
/// titles above the rows, as on the Apple TV app's home; Focused Title Info is the Classic
/// hero, the title, line, overview and backdrop of the focused card. Each is this device's
/// override (nil follows the profile: `clientUI.focusedInfo` / `shelfTransition` /
/// `peekNextRow`, the phone's `display.disableMobileTopCarousel` / `mobileTopShelfMode`, the
/// carousel row from `mobileTopShelfSourceId` / `tvTopShelfSourceId`), else Classic Home: no
/// carousel on TV, info on. The carousel's row defaults to Top 10 (then Trending, then the
/// first row with titles).
@MainActor
final class HomeStyleStore: ObservableObject {
    static let shared = HomeStyleStore()
    private static let log = AppLog(category: "home-carousel")

    /// On for a phone, whose Home has no focused-title hero to show instead.
    #if os(iOS)
    static let defaultTopCarousel = true
    #else
    static let defaultTopCarousel = false
    #endif
    static let defaultFocusedInfo = true
    static let defaultShelfTransition = ShelfTransition.slide

    private let defaults: UserDefaults
    private var observation: AnyCancellable?

    enum Keys {
        static let topCarousel = "homeLayout.topCarousel"
        static let focusedInfo = "homeLayout.focusedTitleInfo"
        static let carouselRow = "homeLayout.carouselRow"
        static let shelfTransition = "homeLayout.shelfTransition"
        static let peekNextRow = "homeLayout.peekNextRow"
        /// The first pass's single choice, Classic or Carousel; read once and removed.
        static let legacyStyle = "homeLayout.homeStyle"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrate(defaults)
        // Through the wrappers, so launch arguments aren't written back as saved settings.
        _topCarouselOverride = Published(initialValue: ServerOverride.bool(defaults, Keys.topCarousel))
        _focusedInfoOverride = Published(initialValue: ServerOverride.bool(defaults, Keys.focusedInfo))
        _carouselRow = Published(initialValue: defaults.string(forKey: Keys.carouselRow))
        _shelfTransitionOverride = Published(initialValue: defaults.string(forKey: Keys.shelfTransition)
            .flatMap(ShelfTransition.init(rawValue:)))
        _peekNextRowOverride = Published(initialValue: ServerOverride.bool(defaults, Keys.peekNextRow))
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in self?.resetOverrides() })
    }

    /// Home Style Carousel was the carousel with plain rows: Top Carousel on, Focused Title
    /// Info off. Classic (or unset) is the defaults. Carousel Row is kept as it was.
    static func migrate(_ defaults: UserDefaults) {
        guard let legacy = defaults.string(forKey: Keys.legacyStyle) else { return }
        if legacy == "carousel" {
            defaults.set(true, forKey: Keys.topCarousel)
            defaults.set(false, forKey: Keys.focusedInfo)
        }
        defaults.removeObject(forKey: Keys.legacyStyle)
        log.info("migrated home style \(legacy)")
    }

    private var profile: ProfileUIValues { ProfileUISettingsStore.shared.values }

    @Published var topCarouselOverride: Bool? {
        didSet { ServerOverride.store(topCarouselOverride, defaults, Keys.topCarousel) }
    }

    var serverTopCarousel: Bool {
        #if os(iOS)
        profile.mobileTopCarousel ?? Self.defaultTopCarousel
        #else
        Self.defaultTopCarousel
        #endif
    }

    var topCarousel: Bool {
        get { topCarouselOverride ?? serverTopCarousel }
        set {
            topCarouselOverride = newValue
            Self.log.info("top carousel \(newValue ? "on" : "off")")
        }
    }

    @Published var focusedInfoOverride: Bool? {
        didSet { ServerOverride.store(focusedInfoOverride, defaults, Keys.focusedInfo) }
    }

    var serverFocusedInfo: Bool { profile.clientUI.focusedInfo ?? Self.defaultFocusedInfo }

    var focusedInfo: Bool {
        get { focusedInfoOverride ?? serverFocusedInfo }
        set { focusedInfoOverride = newValue }
    }

    /// How Focused Title Info, one shelf to a screen, moves between shelves (and
    /// from the carousel's controls into the first one).
    @Published var shelfTransitionOverride: ShelfTransition? {
        didSet { ServerOverride.store(shelfTransitionOverride?.rawValue, defaults, Keys.shelfTransition) }
    }

    var serverShelfTransition: ShelfTransition {
        profile.clientUI.shelfTransition.flatMap(ShelfTransition.init(rawValue:)) ?? Self.defaultShelfTransition
    }

    var shelfTransition: ShelfTransition {
        get { shelfTransitionOverride ?? serverShelfTransition }
        set { shelfTransitionOverride = newValue }
    }

    /// Peek Next Row: the carousel's buttons sit higher, over the top half of the first row,
    /// rather than on the bottom safe area with that row just out of sight. Off by default.
    @Published var peekNextRowOverride: Bool? {
        didSet { ServerOverride.store(peekNextRowOverride, defaults, Keys.peekNextRow) }
    }

    var serverPeekNextRow: Bool { profile.clientUI.peekNextRow ?? false }

    var peekNextRow: Bool {
        get { peekNextRowOverride ?? serverPeekNextRow }
        set { peekNextRowOverride = newValue }
    }

    /// Classic Home: the defaults, drawn exactly as before the carousel.
    var isClassic: Bool { !topCarousel && focusedInfo }

    /// The shelf id this device's carousel shows; nil follows the profile's row, else the
    /// default row.
    @Published var carouselRow: String? {
        didSet {
            ServerOverride.store(carouselRow, defaults, Keys.carouselRow)
            Self.log.info("carousel row \(carouselRow ?? "default")")
        }
    }

    var effectiveCarouselRow: String? { carouselRow ?? profile.carouselRow }

    func resetOverrides() {
        topCarouselOverride = nil
        focusedInfoOverride = nil
        shelfTransitionOverride = nil
        peekNextRowOverride = nil
        carouselRow = nil
    }

    /// The row a Default carousel takes among the rows a profile shows.
    static func defaultRow(in shelves: [String]) -> String? {
        HomeCarouselSource.defaultRows.first(where: shelves.contains) ?? shelves.first
    }

    /// The row Default names in Settings: the profile's (any row the carousel can take, `choices`),
    /// else the default row among the rows Home shows (`shown`).
    func serverRow(choices: [String], shown: [String]) -> String? {
        profile.carouselRow.flatMap { choices.contains($0) ? $0 : nil } ?? Self.defaultRow(in: shown)
    }
}

/// How Focused Title Info moves from shelf to shelf.
enum ShelfTransition: String, CaseIterable, Identifiable, Sendable {
    /// The rows scroll up or down, the next shelf sliding into place.
    case slide
    /// The page fades out, the next shelf takes the place unanimated, and it fades back in.
    case swap

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .slide: "Slide"
        case .swap: "Swap"
        }
    }
}

/// The row the carousel shows on a Home view: the chosen one, else Top 10, else Trending,
/// else the first row with titles. A preferred row still loading holds the carousel
/// (empty) rather than letting a later choice flash in first.
struct HomeCarouselSource: Equatable {
    /// Set as soon as the row is known, so it is left out of the rows below.
    var id: String?
    var shelf: HomeShelf?

    /// The rows a Default carousel takes, in order of preference.
    static let defaultRows = ["top-ten", "trending-movies", "trending-tv"]
    /// The most titles the carousel steps through.
    static let maxSlides = 10

    static func resolve(slots: [HomeSlot], chosen: String?) -> HomeCarouselSource {
        for candidate in [chosen].compactMap { $0 } + defaultRows {
            guard let slot = slots.first(where: { $0.id == candidate }) else { continue }
            switch slot {
            case let .shelf(shelf) where !slides(shelf).isEmpty: return HomeCarouselSource(id: shelf.id, shelf: shelf)
            case .loading: return HomeCarouselSource(id: candidate, shelf: nil)
            default: continue
            }
        }
        for case let .shelf(shelf) in slots where !slides(shelf).isEmpty {
            return HomeCarouselSource(id: shelf.id, shelf: shelf)
        }
        return HomeCarouselSource()
    }

    /// The titles of a row the carousel can show: those that open a details page.
    static func slides(_ shelf: HomeShelf) -> [HomeCard] {
        Array(shelf.shown.filter { $0.target != nil }.prefix(maxSlides))
    }
}
