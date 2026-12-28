import XCTest
@testable import StrmrTV

/// Which recording the guide and the live player's Record button take as the channel's.
@MainActor
final class LiveActiveRecordingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func recording(_ id: String, _ status: String, channel: String = "c1", from: TimeInterval, to: TimeInterval) throws -> Recording {
        let format = Date.ISO8601FormatStyle()
        let json: [String: Any] = ["id": id, "status": status, "channelId": channel, "channelName": "One", "title": "News",
                                   "startAt": now.addingTimeInterval(from).formatted(format),
                                   "endAt": now.addingTimeInterval(to).formatted(format)]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Recording.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func channel() throws -> LiveChannel {
        try JSONDecoder().decode(LiveChannel.self, from: Data(#"{"id":"c1","name":"One","url":"http://example.com/1.ts"}"#.utf8))
    }

    func testRunningWinsAndOthersAreLeftOut() throws {
        let list = [try recording("later", "pending", from: 600, to: 1200),
                    try recording("other", "running", channel: "c2", from: -60, to: 600),
                    try recording("done", "completed", from: -60, to: 600),
                    try recording("queued", "pending", from: -60, to: 600),
                    try recording("live", "running", from: -60, to: 600)]
        XCTAssertEqual(LiveStore.activeRecording(in: list, on: try channel(), now: now)?.id, "live")
        XCTAssertEqual(LiveStore.activeRecording(in: Array(list.prefix(4)), on: try channel(), now: now)?.id, "queued")
        XCTAssertNil(LiveStore.activeRecording(in: Array(list.prefix(3)), on: try channel(), now: now))
    }
}
