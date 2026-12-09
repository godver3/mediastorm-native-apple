import Foundation

/// Settings › Playback › Up/Down Changes Channel: this device only, off by default. When on,
/// live TV's Up / Down step the channel while the bar is down (`LivePlayerViewController+ChannelKeys`).
@MainActor
final class LiveChannelKeysStore: ObservableObject {
    static let shared = LiveChannelKeysStore()

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.key) } }

    private let defaults = UserDefaults.standard
    private static let key = "strmrtv.liveChannelKeys"

    private init() {
        enabled = defaults.bool(forKey: Self.key)
    }
}
