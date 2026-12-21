import Foundation

/// The languages the app's own text comes in (`Resources/Localizable.xcstrings`).
enum AppLanguage: String, CaseIterable, Identifiable {
    /// Whatever the device is set to, English when the app has no translation for it.
    case system
    case english = "en"
    case french = "fr"

    var id: Self { self }

    /// Each language in its own name, so it can be found from any other.
    var label: String {
        switch self {
        case .system: String(localized: "Device Language")
        case .english: "English"
        case .french: "Français"
        }
    }
}

/// Settings › Language: the language of the app's own text on this device. Kept in the app's
/// `AppleLanguages` preference, the one the iOS Settings app's per-app language writes, so the
/// two never disagree. iOS and tvOS read it only at launch: SwiftUI text, `String(localized:)`
/// and date formats all ignore a change while the app runs, so a new choice waits for the next start.
@MainActor
final class AppLanguageStore: ObservableObject {
    static let shared = AppLanguageStore()

    @Published var choice: AppLanguage { didSet { if choice != oldValue { save() } } }

    private static let key = "AppleLanguages"
    private let defaults: UserDefaults
    private let domain: String
    /// The translation this run of the app is showing.
    private let running: String

    init(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "",
         running: String = Bundle.main.preferredLocalizations.first ?? "en") {
        self.defaults = defaults
        self.domain = domain
        self.running = running
        choice = Self.choice(for: defaults.persistentDomain(forName: domain)?[Self.key] as? [String])
    }

    /// The choice an app-level language list stands for; none, or one without a translation, is the device's.
    nonisolated static func choice(for languages: [String]?) -> AppLanguage {
        guard let code = languages?.first.flatMap({ Locale(identifier: $0).language.languageCode?.identifier })
        else { return .system }
        return AppLanguage(rawValue: code) ?? .system
    }

    /// "Close and reopen…" in the language chosen, while the app still shows another; else nil.
    var restartNotice: String? {
        let next = nextLanguage
        guard next != running else { return nil }
        let bundle = Bundle.main.path(forResource: next, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        #if os(tvOS)
        return String(localized: "Close and reopen MediaStorm to change the language: double-press the TV button, then swipe up on the app.",
                      bundle: bundle)
        #else
        return String(localized: "Close and reopen MediaStorm to change the language.", bundle: bundle)
        #endif
    }

    /// The translation the next launch shows.
    private var nextLanguage: String {
        guard choice == .system else { return choice.rawValue }
        let device = defaults.persistentDomain(forName: UserDefaults.globalDomain)?[Self.key] as? [String]
        return Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: device ?? []).first ?? "en"
    }

    private func save() {
        if choice == .system {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set([choice.rawValue], forKey: Self.key)
        }
    }
}
