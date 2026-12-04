#if os(iOS)
import Combine
import Foundation

/// Settings › Playback › Background Audio: whether a playing title keeps playing (as audio)
/// when the app goes to the background. This device's override of the profile's
/// `clientUI.playerBackgroundAudio`; on when neither says. A PiP window keeps playing either way.
@MainActor
final class BackgroundAudioSettingsStore: ObservableObject {
    static let shared = BackgroundAudioSettingsStore()

    @Published var override: Bool? { didSet { ServerOverride.store(override, defaults, Self.key) } }

    var server: Bool? { ProfileUISettingsStore.shared.ui.playerBackgroundAudio }

    var enabled: Bool { ServerOverride.resolve(override, server: server, default: true) }

    private let defaults = UserDefaults.standard
    private static let key = "strmr.mobile.backgroundAudio"
    private var observation: AnyCancellable?

    private init() {
        override = ServerOverride.bool(defaults, Self.key)
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in self?.override = nil })
    }
}
#endif
