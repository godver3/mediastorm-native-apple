import Foundation

extension APIClient {
    /// Changes a scheduled or in-progress recording's padding (`PATCH /api/live/recordings/{id}`).
    /// Before can only change while it is scheduled; the server answers 409 once it has started
    /// (for a new before value) or finished. Returns the updated recording.
    @discardableResult
    func updateRecordingPadding(_ id: String, before: Int? = nil, after: Int? = nil) async throws -> Recording {
        var body: [String: Any] = [:]
        if let before { body["paddingBeforeSeconds"] = before }
        if let after { body["paddingAfterSeconds"] = after }
        return try await send("PATCH", "/api/live/recordings/\(Self.segment(id))",
                              query: ["profileId": profileID], jsonObject: body)
    }
}

/// The padding choices offered, in minutes (the server takes 0–60 min, in seconds).
enum RecordingPaddingSteps {
    static let minutes = [0, 1, 2, 3, 5, 10, 15, 20, 30, 45, 60]

    /// The next step up or down from `seconds` (a value between steps moves to its neighbour).
    static func step(_ seconds: Int, up: Bool) -> Int {
        let current = seconds / 60
        let next = up ? minutes.first { $0 > current } ?? minutes.last! : minutes.last { $0 < current } ?? 0
        return next * 60
    }

    /// "None", "5 min", "1 h".
    static func label(_ seconds: Int) -> String {
        let m = seconds / 60
        if m == 0 { return String(localized: "None") }
        return m == 60 ? String(localized: "1 hr") : String(localized: "\(m) min")
    }
}
