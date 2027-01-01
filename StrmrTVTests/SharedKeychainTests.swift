import XCTest
@testable import StrmrTV

/// Items move to the user-independent Keychain by copying: the old one wins only until then.
final class SharedKeychainTests: XCTestCase {
    private let account = "SharedKeychainTests"

    override func setUp() { clear() }
    override func tearDown() { clear() }

    private func clear() {
        Keychain.delete(account, shared: true)
        Keychain.delete(account, shared: false)
    }

    private func lookup() -> Keychain.Lookup {
        Keychain.sharedLookup(account) { Keychain.lookup(account, shared: false) }
    }

    func testOldItemIsCopiedAndKept() {
        XCTAssertTrue(Keychain.write(Data("old".utf8), account: account, shared: false))
        XCTAssertEqual(lookup().string, "old")
        XCTAssertEqual(Keychain.lookup(account, shared: true).string, "old")
        XCTAssertEqual(Keychain.lookup(account, shared: false).string, "old")
    }

    func testSharedItemWinsOverOldOne() {
        XCTAssertTrue(Keychain.write(Data("new".utf8), account: account, shared: true))
        let result = Keychain.sharedLookup(account) { .found(Data("old".utf8)) }
        XCTAssertEqual(result.string, "new")
    }

    func testNothingSavedAnywhereIsNotFound() {
        guard case .notFound = lookup() else { return XCTFail("expected .notFound, got \(lookup())") }
    }

    /// A failed read of the old item must not turn into "nothing saved".
    func testFailedOldReadStaysFailed() {
        guard case .failed(-25308) = Keychain.sharedLookup(account, old: { .failed(-25308) }) else {
            return XCTFail("expected .failed")
        }
    }

    func testWholeTVAccountsAreShared() {
        XCTAssertEqual(Keychain.sharedAccounts, ["session", "remoteAccess", "serverURL", "clientID"])
    }

    func testServerURLRoundTripsAsURL() {
        let url = "https://media.example.com:8443/base"
        XCTAssertEqual(Keychain.Lookup.found(Data(url.utf8)).url?.absoluteString, url)
    }

    func testSettingsSnapshotLeavesOutIdentity() throws {
        let data = try XCTUnwrap(SharedSettingsSnapshot.encode([
            AppSession.Key.serverURL: Data([1]), Config.clientIDKey: "id",
            AppSession.Key.autoProfileID: "p1", "live.captionsOn": true,
        ]))
        let back = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(Set(back.keys), [AppSession.Key.autoProfileID, "live.captionsOn"])
    }
}
