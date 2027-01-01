import Foundation
import Security

/// What belongs to the whole TV rather than to one Apple TV user (sign-in, remote access
/// pairing, server address, client ID) is kept in tvOS's user-independent Keychain. Once the
/// app runs as the current Apple TV user, nothing else it saved before is readable, so these
/// have to be there before that entitlement ships. On iOS they stay where they always were.
///
/// Older copies are only ever copied, and a failed shared write falls back to them.
extension Keychain {
    static let sharedAccounts: Set<String> = ["session", "remoteAccess", SharedValue.server.rawValue, SharedValue.clientID.rawValue]

    /// The shared item, else the one from before (copied over on the way).
    static func sharedLookup(_ account: String, old: () -> Lookup) -> Lookup {
        let found = lookup(account, shared: true)
        guard case .notFound = found else { return found }
        let previous = old()
        if case let .found(data) = previous {
            let saved = write(data, account: account, shared: true)
            AppLog(category: "keychain").notice("copied \(account) to the shared Keychain: \(saved ? "saved" : "failed")")
        }
        return previous
    }
}

/// Settings-style values that used to be in UserDefaults.
enum SharedValue: String {
    case server = "serverURL"
    case clientID

    /// The saved string; `.failed` means it couldn't be read, not that there is none.
    func lookup(old: () -> String?) -> Keychain.Lookup {
        #if os(tvOS)
        let previous = old().map { Keychain.Lookup.found(Data($0.utf8)) } ?? .notFound
        let result = Keychain.sharedLookup(rawValue) { previous }
        // UserDefaults keeps an up-to-date copy, so an unreadable Keychain needn't matter.
        if case .failed = result, case .found = previous { return previous }
        return result
        #else
        old().map { .found(Data($0.utf8)) } ?? .notFound
        #endif
    }

    func save(_ value: String?) {
        #if os(tvOS)
        if let value {
            if !Keychain.write(Data(value.utf8), account: rawValue, shared: true) {
                // A stale shared value would win over the UserDefaults copy.
                Keychain.delete(rawValue, shared: true)
                AppLog(category: "keychain").error("couldn't save \(rawValue) to the shared Keychain")
            }
        } else {
            Keychain.delete(rawValue, shared: true)
        }
        #endif
    }
}

#if os(tvOS)
/// A copy of this TV's on-device settings in the shared Keychain, for each Apple TV user to
/// start from once they have separate ones. Written at launch and on leaving the app.
enum SharedSettingsSnapshot {
    static let account = "settingsSnapshot"
    private static let excluded: Set<String> = [AppSession.Key.serverURL, Config.clientIDKey]

    static func encode(_ settings: [String: Any]) -> Data? {
        let kept = settings.filter { !excluded.contains($0.key) }
        return try? PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0)
    }

    static func save() {
        guard let id = Bundle.main.bundleIdentifier,
              let settings = UserDefaults.standard.persistentDomain(forName: id), let data = encode(settings) else { return }
        if !Keychain.write(data, account: account, shared: true) {
            AppLog(category: "keychain").error("couldn't save the settings snapshot (\(data.count) bytes)")
        }
    }
}
#endif
