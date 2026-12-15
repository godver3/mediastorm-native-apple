import AetherEngine
import Foundation

/// Mirrors AetherEngine's diagnostic lines into the app log under `[engine]`, so a submitted log
/// shows what the engine did (a live re-cut, an audio timestamp gap, an output change) and not
/// only what the player saw. The engine hands over its info lines with credentials already
/// stripped; its per-segment trace stays in OSLog, and the loopback server's line per request is
/// left out (a live session makes several a segment, and they would push the rest out of the
/// 4 MB file). A burst is capped at `limit` lines per `window`, and the count dropped is logged
/// when the next window opens.
enum EngineLogBridge {
    private static let limit = 60
    private static let window: TimeInterval = 10
    private static let log = AppLog(category: "engine")
    private static let lock = NSLock()
    nonisolated(unsafe) private static var windowStart = Date.distantPast
    nonisolated(unsafe) private static var lines = 0
    nonisolated(unsafe) private static var dropped = 0
    nonisolated(unsafe) private static var liveSourceObserver: (@Sendable (LiveSourceEvent) -> Void)?

    /// What the engine's TS -> fMP4 live path says about its source, read off its log lines
    /// (`LiveOutageResync`); the engine has no API for them.
    enum LiveSourceEvent: Equatable {
        /// A hole in the video, in seconds.
        case videoGap(Double)
        /// The source went quiet past its cadence.
        case sourceStopped
        /// A segment was cut: the source is delivering.
        case segmentCut
    }

    /// Called for each `LiveSourceEvent`, on the engine's thread. nil stops it.
    static func observeLiveSource(_ observer: (@Sendable (LiveSourceEvent) -> Void)?) {
        lock.lock()
        liveSourceObserver = observer
        lock.unlock()
    }

    static func install() {
        EngineLog.handler = { line in
            guard !line.hasPrefix("[HLSLocalServer] GET "), !isTrickPlayNoise(line) else { return }
            if let event = liveSourceEvent(in: line) {
                lock.lock()
                let observer = liveSourceObserver
                lock.unlock()
                observer?(event)
            }
            if isAlwaysKept(line) {
                log.info(line)
                return
            }
            let (pass, droppedBefore) = admit()
            if droppedBefore > 0 { log.info("(\(droppedBefore) engine lines dropped)") }
            if pass { log.info(line) }
        }
    }

    /// The lines, as AetherEngine 7.61 to 7.83 write them:
    /// `[VideoPacketProgress] event=gap route=native previous=751.944 dts=755.984 gap=4.040 cadence=0.040`,
    /// `[HLSVideoEngine] #446 source stopped delivering (...)`,
    /// `[VideoSegmentProvider] #446 the source stopped delivering with the consumer at 72 of 73 (...)` and
    /// `[HLSSegmentProducer] live seg-74 finalized: start=740.000s dur=16.000s sound=740.016..755.995s`.
    static func liveSourceEvent(in line: String) -> LiveSourceEvent? {
        if line.hasPrefix("[VideoPacketProgress] event=gap route=native ") {
            guard let field = line.split(separator: " ").first(where: { $0.hasPrefix("gap=") }),
                  let seconds = Double(field.dropFirst(4)) else { return nil }
            return .videoGap(seconds)
        }
        if line.hasPrefix("[HLSSegmentProducer] live seg-"), line.contains(" finalized:") { return .segmentCut }
        if line.hasPrefix("[HLSVideoEngine] #446 source stopped delivering")
            || line.hasPrefix("[VideoSegmentProvider] #446 the source stopped delivering") {
            return .sourceStopped
        }
        return nil
    }

    /// Scrubbing-thumbnail misses: a reload fires dozens at once and they used to spend the whole
    /// window's budget, dropping the gate lines that show the reload's A/V offset.
    private static func isTrickPlayNoise(_ line: String) -> Bool {
        line.hasPrefix("[HLSLocalServer] -> 404 /iframe")
            || (line.hasPrefix("[HLSLocalServer] send failed for /iframe"))
    }

    /// A/V-sync evidence, a few lines per load or restart, so it bypasses the cap.
    private static func isAlwaysKept(_ line: String) -> Bool {
        line.hasPrefix("[HLSSegmentProducer] video gate open")
            || line.hasPrefix("[HLSSegmentProducer] audio gate open")
            || line.hasPrefix("[HLSSegmentProducer] WARNING: audio gate")
            || line.hasPrefix("[HLSSegmentProducer] init OK")
            || line.hasPrefix("[HLSVideoEngine] audio:")
            || line.hasPrefix("[HLSVideoEngine] initial producer anchored")
            || line.hasPrefix("[NativeAVPlayerHost]") && line.contains(" load url=")
            || line.hasPrefix("[AetherEngine] reload")
    }

    /// Whether this line fits the current window, and how many the previous window dropped.
    private static func admit() -> (Bool, Int) {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        var droppedBefore = 0
        if now.timeIntervalSince(windowStart) >= window {
            droppedBefore = dropped
            windowStart = now
            lines = 0
            dropped = 0
        }
        guard lines < limit else {
            dropped += 1
            return (false, droppedBefore)
        }
        lines += 1
        return (true, droppedBefore)
    }
}
