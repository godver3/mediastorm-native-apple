import Combine
import Foundation

/// Settings › Playback › Auto Switch Sources: whether a movie or episode moves to another
/// source by itself when the server reports its source broken or too slow, or playback keeps
/// stalling (`PlayerViewController+AutoSwitch`). This device's override (nil follows the
/// profile's `clientUI.autoSwitchSources`); on when neither says.
@MainActor
final class AutoSwitchSettingsStore: ObservableObject {
    static let shared = AutoSwitchSettingsStore()

    @Published var override: Bool? { didSet { ServerOverride.store(override, defaults, Self.key) } }

    var enabled: Bool {
        get { ServerOverride.resolve(override, server: server, default: true) }
        set { override = newValue }
    }

    var server: Bool? { ProfileUISettingsStore.shared.ui.autoSwitchSources }

    private let defaults = UserDefaults.standard
    private static let key = "strmrtv.autoSwitchSources"
    private var observation: AnyCancellable?

    private init() {
        override = ServerOverride.bool(defaults, Self.key)
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in self?.override = nil })
    }
}
