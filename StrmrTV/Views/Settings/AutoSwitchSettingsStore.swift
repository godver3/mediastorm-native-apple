import Combine
import Foundation

/// Settings › Playback › Auto Switch Sources: whether a movie or episode moves to another
/// source by itself when the server reports its source broken or too slow, or playback keeps
/// stalling (`PlayerViewController+AutoSwitch`). Follows the profile's
/// `clientUI.autoSwitchSources` (settings.json); on when it doesn't say. The Settings row and
/// this device's override are retired (off only left a broken source stalling), so an override
/// stored earlier is cleared.
@MainActor
final class AutoSwitchSettingsStore: ObservableObject {
    static let shared = AutoSwitchSettingsStore()

    var enabled: Bool { server ?? true }

    var server: Bool? { ProfileUISettingsStore.shared.ui.autoSwitchSources }

    private let defaults = UserDefaults.standard
    private static let key = "strmrtv.autoSwitchSources"
    private var observation: AnyCancellable?

    private init() {
        defaults.removeObject(forKey: Self.key)
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: {})
    }
}
