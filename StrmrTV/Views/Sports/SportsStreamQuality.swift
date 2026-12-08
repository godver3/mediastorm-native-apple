import Foundation

/// What `POST /api/video/live/quality` detected on a stream (Expo `SportsProbedQuality`):
/// ffprobe on the server, which never starts a playback session.
struct SportsProbedQuality: Decodable, Equatable, Sendable {
    struct Audio: Decodable, Equatable, Sendable {
        var codec: String?
        var channels: Int?
        var layout: String?
        var language: String?
        var bitrateBps: Int64?
    }

    var width: Int?
    var height: Int?
    var codec: String?
    var frameRate: Double?
    var bitrateBps: Int64?
    var adaptive: Bool?
    var audio: [Audio]?
}

/// Where a stream's quality check stands.
enum SportsQualityCheck: Equatable {
    case checking
    /// "Available" lines: video, audio, adaptive note.
    case available([String])
    /// The stream could not be checked, or nothing was detected.
    case failed(String)
}

extension APIClient {
    /// Probes one stream's video and audio without playing it (up to 30 s on the server).
    func sportsStreamQuality(_ match: SportsStreamMatch) async throws -> SportsProbedQuality {
        var object: [String: Any] = ["url": match.channelUrl, "profileId": profileID, "channelId": match.channelId]
        if let source = match.sourceId { object["sourceId"] = source }
        if let index = match.stremioStreamIndex { object["stremioStreamIndex"] = index }
        return try await send("POST", "/api/video/live/quality", jsonObject: object, timeout: 40)
    }
}

/// Per-picker quality checks (Expo `useSportsQualityProbe`, one stream at a time on demand):
/// a long press on a stream row checks it and the row shows the result.
@MainActor
final class SportsQualityChecks: ObservableObject {
    @Published private(set) var states: [String: SportsQualityCheck] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    func state(_ match: SportsStreamMatch) -> SportsQualityCheck? { states[match.id] }

    func check(_ match: SportsStreamMatch) {
        guard states[match.id] != .checking else { return }
        states[match.id] = .checking
        tasks[match.id] = Task { [weak self] in
            let result: SportsQualityCheck
            do {
                let quality = try await APIClient.shared.sportsStreamQuality(match)
                let lines = Self.lines(quality)
                result = lines.isEmpty ? .failed(String(localized: "Quality not detected · playback may still work"))
                    : .available(lines)
            } catch is CancellationError {
                return
            } catch {
                result = .failed(Self.message(error))
            }
            guard !Task.isCancelled else { return }
            self?.states[match.id] = result
            self?.tasks[match.id] = nil
        }
    }

    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        states = states.filter { $0.value != .checking }
    }

    /// The row's quality line(s), or the status while checking.
    static func summary(_ state: SportsQualityCheck?) -> [String] {
        switch state {
        case nil: return []
        case .checking: return [String(localized: "Checking stream quality…")]
        case let .available(lines): return lines
        case let .failed(message): return [message]
        }
    }

    static func message(_ error: Error) -> String {
        switch (error as? APIError)?.failure?.status {
        case 404: return String(localized: "Stream unavailable · channel not found")
        case 409: return String(localized: "Provider connection limit reached")
        case 429: return String(localized: "Quality checker busy · try again shortly")
        case 504: return String(localized: "Check timed out")
        case 502: return String(localized: "Stream unavailable or quality not detected")
        default:
            if (error as? URLError)?.code == .timedOut { return String(localized: "Check timed out") }
            return String(localized: "Quality not detected · playback may still work")
        }
    }

    /// Expo `sportsProbedQualityLines`.
    nonisolated static func lines(_ q: SportsProbedQuality) -> [String] {
        let adaptive = q.adaptive == true
        var resolution = ""
        if let height = q.height, height > 0 {
            resolution = q.width.map { "\($0) × \(height)" } ?? "\(height)p"
        }
        let video = [
            resolution,
            q.frameRate.map { $0 > 0 ? "\(trim($0)) fps" : "" } ?? "",
            q.codec?.uppercased() ?? "",
            q.bitrateBps.map { $0 > 0 ? "\(trim(Double($0) / 1e6)) Mbps" : "" } ?? "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        var seen = Set<String>()
        let audio = (q.audio ?? []).map { a in
            [
                a.codec?.uppercased() ?? "",
                a.layout?.isEmpty == false ? a.layout! : (a.channels.map { "\($0) ch" } ?? ""),
                a.language ?? "",
                a.bitrateBps.map { $0 > 0 ? "\(Int((Double($0) / 1000).rounded())) kbps" : "" } ?? "",
            ].filter { !$0.isEmpty }.joined(separator: " · ")
        }.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: " / ")
        var lines: [String] = []
        if !video.isEmpty { lines.append((adaptive ? "Available video · " : "Video · ") + video) }
        if !audio.isEmpty { lines.append("Audio · " + audio) }
        if adaptive, !lines.isEmpty { lines.append(String(localized: "Adaptive stream · playback quality may vary")) }
        return lines
    }

    private nonisolated static func trim(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}
