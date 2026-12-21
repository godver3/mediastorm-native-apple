import XCTest
@testable import StrmrTV

@MainActor
final class AppLanguageTests: XCTestCase {
    private let suite = "AppLanguageTests"

    override func tearDown() async throws { UserDefaults.standard.removePersistentDomain(forName: suite) }

    func testChoiceFromLanguageList() {
        XCTAssertEqual(AppLanguageStore.choice(for: nil), .system)
        XCTAssertEqual(AppLanguageStore.choice(for: []), .system)
        XCTAssertEqual(AppLanguageStore.choice(for: ["fr-CA", "en"]), .french)
        XCTAssertEqual(AppLanguageStore.choice(for: ["en-GB"]), .english)
        XCTAssertEqual(AppLanguageStore.choice(for: ["pl"]), .system)
    }

    func testChoiceIsSavedAndCleared() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = AppLanguageStore(defaults: defaults, domain: suite, running: "en")
        XCTAssertEqual(store.choice, .system)
        store.choice = .french
        XCTAssertEqual(AppLanguageStore(defaults: defaults, domain: suite, running: "en").choice, .french)
        store.choice = .system
        XCTAssertNil(defaults.persistentDomain(forName: suite)?["AppleLanguages"])
    }

    func testRestartNoticeOnlyWhileLanguagesDiffer() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = AppLanguageStore(defaults: defaults, domain: suite, running: "en")
        store.choice = .english
        XCTAssertNil(store.restartNotice)
        store.choice = .french
        XCTAssertTrue(try XCTUnwrap(store.restartNotice).contains("MediaStorm"))
    }

    func testFrenchIsBundled() throws {
        XCTAssertTrue(Bundle.main.localizations.contains("fr"))
        let path = try XCTUnwrap(Bundle.main.path(forResource: "fr", ofType: "lproj"))
        let french = try XCTUnwrap(Bundle(path: path))
        XCTAssertEqual(String(localized: "Settings", bundle: french), "Paramètres")
    }
}
