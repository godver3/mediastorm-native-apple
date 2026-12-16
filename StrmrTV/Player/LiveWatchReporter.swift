import Foundation

/// Live TV watch-time heartbeats: `POST /history/progress` with `mediaType: "live"` every 10 s
/// while the channel plays, as the Expo player sent them. The server counts the wall-clock time
/// between a channel's heartbeats as viewing (the admin dashboard's Live TV watch time); live
/// rows never enter continue watching or watched history. `position` is the time played since
/// tuning, `duration` that plus a day (the Expo shape: a live stream has no real duration).
@MainActor
final class LiveWatchReporter {
    static let interval: TimeInterval = 10

    private var timer: Timer?
    private var playedSeconds: Double = 0
    private var lastTick: Date?
    private var channelID: String?
    /// The channel on screen, and whether it is playing right now.
    private let current: () -> (channel: LiveChannel, playing: Bool)?

    init(current: @escaping () -> (channel: LiveChannel, playing: Bool)?) {
        self.current = current
    }

    func start() {
        guard timer == nil else { return }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Stops the heartbeats, with a last paused one so the server closes the viewing span.
    func stop() {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        if let now = current(), now.channel.id == channelID { send(now.channel, paused: true) }
        lastTick = nil
    }

    private func tick() {
        guard let now = current() else { return }
        let date = Date()
        if now.channel.id != channelID {
            // Another channel: its own row, counted from its first heartbeat.
            channelID = now.channel.id
            playedSeconds = 0
        } else if now.playing, let last = lastTick {
            playedSeconds += date.timeIntervalSince(last)
        }
        lastTick = date
        guard now.playing else { return }
        send(now.channel, paused: false)
    }

    private func send(_ channel: LiveChannel, paused: Bool) {
        let position = max(playedSeconds, 1)
        var ids: [String: String] = [:]
        if let tvg = channel.tvgId, !tvg.isEmpty { ids["tvgId"] = tvg }
        var body: [String: Any] = [
            "mediaType": "live",
            "itemId": channel.id,
            "movieName": channel.name,
            "position": position,
            "duration": position + 86_400,
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "isPaused": paused,
            "playbackEnded": false,
        ]
        if !ids.isEmpty { body["externalIds"] = ids }
        Task { await APIClient.shared.reportProgress(body) }
    }
}
