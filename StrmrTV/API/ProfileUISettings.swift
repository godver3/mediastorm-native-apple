import Combine
import Foundation

/// The profile's `clientUI` settings (GET /api/users/{id}/settings): the server-side defaults
/// for choices the native apps also keep per device. Every field is optional; a server that
/// predates `clientUI` sends none, and the app's built-in default applies. Enum-like strings
/// are the apps' own raw values; an unknown one is ignored.
struct ClientUISettings: Codable, Equatable, Sendable {
    var navigationTabOrder: [String]?
    var menuStyle: String?
    var autoSwitchSources: Bool?
    var sportsSpoilerMode: String?
    var homeLogoScale: Double?
    var detailsLogoScale: Double?
    var shelfStyles: [String: String]?
    var styleCardSizes: [String: String]?
    var cardText: String?
    var heroTextSize: String?
    var expandedCardInfo: Bool?
    var animateExpansion: Bool?
    var viewSwitcher: Bool?
    var focusedInfo: Bool?
    var shelfTransition: String?
    var peekNextRow: Bool?
    var defaultHomeViewId: String?
    var gridCardSize: String?
    var detailsButtonsInMore: [String]?
    var detailsQualityToRow: Bool?
    var liveGuidePreview: String?
    var liveGuideModeTV: String?
    var liveGuideModeMobile: String?
    var showClock: Bool?
    var downloadsDeleteWatched: Bool?
    var playerBackgroundAudio: Bool?
    var mobileListsKind: String?
    var mobileFilmographySort: String?
}

/// The profile values the device overrides layer over: `clientUI`, plus the existing fields
/// (live categories, top carousel) not already read with Home's layout.
struct ProfileUIValues: Codable, Equatable, Sendable {
    var clientUI = ClientUISettings()
    var liveCategories: [String]?
    var disableMobileTopCarousel: Bool?
    var mobileTopShelfMode: String?
    var mobileTopShelfSourceID: String?
    var tvTopShelfSourceID: String?
    /// `display.appearance.accentColor`: "#RRGGBB", or nil / empty for the brand default
    /// (`AppAccent`).
    var accentColor: String?
    /// `display.appearance.backgroundColor`: "#RRGGBB" (`PageColor.nearest`).
    var backgroundColor: String?

    /// Decodes the profile settings document, tolerating any missing section.
    static func decode(_ data: Data) -> ProfileUIValues? {
        struct Appearance: Decodable { let accentColor: String?; let backgroundColor: String? }
        struct Display: Decodable {
            let disableMobileTopCarousel: Bool?
            let appearance: Appearance?
        }
        struct Live: Decodable { let selectedCategories: [String]? }
        struct Home: Decodable {
            let mobileTopShelfMode: String?
            let mobileTopShelfSourceId: String?
            let tvTopShelfSourceId: String?
        }
        struct Doc: Decodable {
            let clientUI: ClientUISettings?
            let display: Display?
            let liveTV: Live?
            let homeShelves: Home?
        }
        guard let doc = try? JSONDecoder().decode(Doc.self, from: data) else { return nil }
        return ProfileUIValues(clientUI: doc.clientUI ?? ClientUISettings(),
                               liveCategories: doc.liveTV?.selectedCategories,
                               disableMobileTopCarousel: doc.display?.disableMobileTopCarousel,
                               mobileTopShelfMode: doc.homeShelves?.mobileTopShelfMode,
                               mobileTopShelfSourceID: doc.homeShelves?.mobileTopShelfSourceId,
                               tvTopShelfSourceID: doc.homeShelves?.tvTopShelfSourceId,
                               accentColor: doc.display?.appearance?.accentColor,
                               backgroundColor: doc.display?.appearance?.backgroundColor)
    }

    /// Whether a phone's Home shows the top carousel by the profile, nil when it doesn't say.
    var mobileTopCarousel: Bool? {
        if mobileTopShelfMode == "disabled" { return false }
        if let disableMobileTopCarousel { return !disableMobileTopCarousel }
        return mobileTopShelfMode == nil ? nil : true
    }

    /// The carousel's row by the profile, nil for the default row.
    var carouselRow: String? {
        #if os(iOS)
        let id = mobileTopShelfMode == "shelf" ? mobileTopShelfSourceID : nil
        #else
        let id = tvTopShelfSourceID
        #endif
        return id?.isEmpty == false ? id : nil
    }
}

/// Device override over a server default: the pattern every synced setting follows. A nil
/// override follows the profile; a nil (or unknown) profile value falls back to the app's own
/// default. Pure, for tests.
enum ServerOverride {
    static func resolve<T>(_ device: T?, server: T?, default fallback: T) -> T {
        device ?? server ?? fallback
    }

    /// A raw-value enum override over the profile's raw string.
    static func resolve<T: RawRepresentable>(_ device: T?, server: String?, default fallback: T) -> T
        where T.RawValue == String {
        device ?? server.flatMap(T.init(rawValue:)) ?? fallback
    }

    /// Per-key maps: the device's entry, else the profile's (unknown values dropped).
    static func merge<V>(_ device: [String: V], server: [String: String]?, _ parse: (String) -> V?) -> [String: V] {
        var result = (server ?? [:]).compactMapValues(parse)
        for (key, value) in device { result[key] = value }
        return result
    }

    /// A saved plist value, nil when unset. Launch arguments arrive as strings, so Bools are
    /// read through `bool(forKey:)`.
    static func bool(_ defaults: UserDefaults, _ key: String) -> Bool? {
        defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key)
    }

    static func store(_ value: Any?, _ defaults: UserDefaults, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

/// The active profile's `ProfileUIValues`, cached per profile so a launch draws with the last
/// known values before the server answers. Stores that layer a device override over one of
/// these forward its changes (`observe`).
@MainActor
final class ProfileUISettingsStore: ObservableObject {
    static let shared = ProfileUISettingsStore()

    @Published private(set) var values: ProfileUIValues {
        didSet { Self.registerAppStorageDefaults(values.clientUI, defaults) }
    }
    var ui: ClientUISettings { values.clientUI }

    /// Called by Settings' Reset to Server Defaults; each store registers its reset.
    private var resets: [@MainActor () -> Void] = []

    private let defaults: UserDefaults
    private static let cacheKey = "profileUI.cache"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initial = Self.cached(defaults, APIClient.shared.profileID) ?? ProfileUIValues()
        _values = Published(initialValue: initial)
        Self.registerAppStorageDefaults(initial.clientUI, defaults)
    }

    /// Settings views read through `@AppStorage`: the profile's values go in the registration
    /// domain, so a key this device never set (or cleared) reads the profile's value, and a
    /// saved one is the device's override.
    enum AppStorageKeys {
        static let guidePreview = "live.guidePreview"
        static let guidePreviewLarge = "live.guidePreviewLarge"
        static let guidePreviewLargest = "live.guidePreviewLargest"
        static let liveModeTV = "live.mode"
        static let liveModeMobile = "live.mobile.mode"
        static let listsKind = "mobile.lists.kind"
        static let filmographySort = "strmr.mobile.filmographySort"
        static let all = [guidePreview, guidePreviewLarge, guidePreviewLargest, liveModeTV, liveModeMobile,
                          listsKind, filmographySort]
    }

    /// The registered values for `ui`; each falls back to the app's own default (the
    /// `@AppStorage` default) when the profile names none or one this app doesn't know.
    nonisolated static func appStorageDefaults(_ ui: ClientUISettings) -> [String: Any] {
        func pick(_ value: String?, _ known: [String], _ fallback: String) -> String {
            value.flatMap { known.contains($0) ? $0 : nil } ?? fallback
        }
        let preview = pick(ui.liveGuidePreview, ["off", "small", "large", "largest"], "off")
        return [
            AppStorageKeys.guidePreview: preview != "off",
            AppStorageKeys.guidePreviewLarge: preview == "large",
            AppStorageKeys.guidePreviewLargest: preview == "largest",
            AppStorageKeys.liveModeTV: pick(ui.liveGuideModeTV, ["guide", "channels"], "guide"),
            AppStorageKeys.liveModeMobile: pick(ui.liveGuideModeMobile, ["guide", "channels"], "channels"),
            AppStorageKeys.listsKind: ui.mobileListsKind ?? "",
            AppStorageKeys.filmographySort: pick(ui.mobileFilmographySort, ["popular", "chronological"], "popular"),
        ]
    }

    private static func registerAppStorageDefaults(_ ui: ClientUISettings, _ defaults: UserDefaults) {
        defaults.register(defaults: appStorageDefaults(ui))
    }

    func refresh() async {
        let profile = APIClient.shared.profileID
        guard let data = await APIClient.shared.profileSettingsData(),
              let fresh = ProfileUIValues.decode(data),
              APIClient.shared.profileID == profile else {
            if APIClient.shared.profileID == profile, let cached = Self.cached(defaults, profile), cached != values {
                values = cached
            }
            return
        }
        if fresh != values { values = fresh }
        var cache = defaults.dictionary(forKey: Self.cacheKey) as? [String: Data] ?? [:]
        cache[profile] = try? JSONEncoder().encode(fresh)
        defaults.set(cache, forKey: Self.cacheKey)
    }

    /// Calls `changed` whenever the profile's values change (a store re-publishing), and
    /// registers the store's reset for Reset to Server Defaults.
    func observe(_ changed: @escaping @MainActor () -> Void,
                 reset: @escaping @MainActor () -> Void) -> AnyCancellable {
        resets.append(reset)
        return $values.dropFirst().sink { _ in MainActor.assumeIsolated { changed() } }
    }

    /// Clears every device override of a synced setting, so all follow the profile again.
    func resetAllOverrides() {
        resets.forEach { $0() }
        ShelfOrderStore.shared.reset()
        AppStorageKeys.all.forEach(defaults.removeObject(forKey:))
        defaults.removeObject(forKey: LiveStore.categoriesKey(APIClient.shared.profileID))
    }

    private static func cached(_ defaults: UserDefaults, _ profile: String) -> ProfileUIValues? {
        guard let data = (defaults.dictionary(forKey: cacheKey) as? [String: Data])?[profile] else { return nil }
        return try? JSONDecoder().decode(ProfileUIValues.self, from: data)
    }
}

extension APIClient {
    /// The profile's settings document, raw.
    func profileSettingsData() async -> Data? {
        try? await sendRaw("GET", "/api/users/\(Self.segment(profileID))/settings", promptOnLock: false, timeout: 10)
    }
}
