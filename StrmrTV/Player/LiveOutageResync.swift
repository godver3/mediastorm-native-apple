import AetherEngine
import Combine
import Foundation

/// Re-syncs a live channel after its provider had an outage. Some IPTV providers go quiet for 15 to
/// 20 s and then resume, often with seconds of video missing (2 to 4.5 s holes) while the audio
/// carries on. On the engine's TS -> fMP4 path (an HEVC channel from a server HLS session) AVPlayer
/// can then play on with the picture behind the sound until a seek, which is why a Right press
/// fixed it for the reporter. So the player seeks once by itself, after the playhead has played
/// through what the provider sent on resuming.
///
/// The engine logs an outage, a hole and each segment it cuts, but has no API for them
/// (`EngineLogBridge.LiveSourceEvent`). A hole is logged when the packet after it is read, and a
/// resumption when the first segment after the outage is cut; both are at the front of what the
/// server has delivered, which the playhead reaches at most the playlist's hold-back (three target
/// durations) plus one segment later. Each later event pushes the seek further out, so a burst of
/// them gets one seek.
///
/// The seek is the one the transport uses. Without a rewind window `seek(to:)` is refused, so it
/// jumps to AVPlayer's live point, where the playhead normally is; it waits while that point is
/// behind the playhead (just after the engine swapped the item) rather than jump back. With a
/// rewind window it seeks to where it is.
@MainActor
final class LiveOutageResync {
    /// Shorter holes are a frame or two lost; longer jumps are timestamp breaks the engine folds.
    nonisolated static let gapRange: ClosedRange<Double> = 1...30
    nonisolated private static let margin: Double = 5
    /// Waiting for the live point to catch up, this long past the target it gives up.
    private static let giveUpAfter: Double = 60

    private let engine: AetherEngine
    private let log: AppLog
    private var cancellables = Set<AnyCancellable>()
    /// The source went quiet; the next cut segment is its resumption.
    private var outage = false
    /// The playhead (session time) the seek waits for, nil when nothing is pending.
    private(set) var target: Double?

    init(engine: AetherEngine, log: AppLog) {
        self.engine = engine
        self.log = log
    }

    func start() {
        EngineLogBridge.observeLiveSource { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.note(event) } }
        }
        engine.clock.$currentTime
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] time in self?.check(time) }
            .store(in: &cancellables)
    }

    func stop() {
        EngineLogBridge.observeLiveSource(nil)
        cancellables.removeAll()
        reset()
    }

    /// A new tune: a pending seek belonged to the stream before it.
    func reset() {
        target = nil
        outage = false
    }

    func note(_ event: EngineLogBridge.LiveSourceEvent) {
        guard engine.isLive, engine.videoRoute == .loopback else { return }
        switch event {
        case .sourceStopped:
            outage = true
        case .segmentCut:
            guard outage else { return }
            outage = false
            arm("the provider resumed after an outage")
        case let .videoGap(seconds):
            guard Self.gapRange.contains(seconds) else { return }
            arm("\(String(format: "%.1f", seconds)) s hole in the video")
        }
    }

    private func arm(_ reason: String) {
        let wanted = engine.clock.currentTime + Self.horizon(targetDuration: engine.liveTargetDurationSeconds)
        target = max(target ?? wanted, wanted)
        log.notice("outage resync: \(reason); re-syncing once the playhead passes \(String(format: "%.1f", target ?? wanted)) s")
    }

    /// How far ahead of the playhead the front of the delivered stream can lie.
    nonisolated static func horizon(targetDuration: Double?) -> Double {
        let duration = targetDuration.flatMap { $0 > 0 ? $0 : nil } ?? 10
        return 4 * duration + margin
    }

    private func check(_ time: Double) {
        guard let pending = target, time >= pending else { return }
        guard engine.videoRoute == .loopback else { target = nil; return }
        guard case .playing = engine.state, !engine.isSeeking else { return }
        if engine.clock.seekableLiveRange != nil {
            target = nil
            log.notice("outage resync: seeking in place at \(String(format: "%.1f", time)) s")
            Task { [engine] in await engine.seek(to: engine.clock.currentTime) }
            return
        }
        guard let edge = engine.currentItemLiveEdgeTime, edge >= time - 3 else {
            if time > pending + Self.giveUpAfter {
                target = nil
                log.notice("outage resync: the live point stayed behind the playhead; not re-syncing")
            }
            return
        }
        target = nil
        log.notice("outage resync: jumping to the live point (\(String(format: "%.1f", edge)) s, playhead \(String(format: "%.1f", time)) s)")
        Task { [engine] in await engine.seekToLiveEdge() }
    }
}
