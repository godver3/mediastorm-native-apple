import Foundation

extension AppSession {
    /// Whether "Change Server" can be backed out of: a server is in use, or a pairing is saved.
    var canCancelServerChange: Bool { serverURL != nil || RemoteAccess.shared.pairing != nil }

    /// The saved server address. `.failed` is not "no server": nothing may be forgotten on it.
    func lookupSavedServer() -> Keychain.Lookup {
        SharedValue.server.lookup { defaults.url(forKey: Key.serverURL)?.absoluteString }
    }

    /// At launch, an address that couldn't be read gets a few more tries a second apart.
    func lookupSavedServerRetrying() async -> Keychain.Lookup {
        for _ in 0..<5 {
            let result = lookupSavedServer()
            guard case .failed = result else { return result }
            try? await Task.sleep(for: .seconds(1))
        }
        return lookupSavedServer()
    }

    func saveServer(_ url: URL?) {
        SharedValue.server.save(url?.absoluteString)
        if let url { defaults.set(url, forKey: Key.serverURL) } else { defaults.removeObject(forKey: Key.serverURL) }
    }
}
