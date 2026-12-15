import XCTest
@testable import StrmrTV

/// The live re-sync after a provider outage: reading the engine's lines, and how far ahead of the
/// playhead the resumed stream can lie.
final class LiveOutageResyncTests: XCTestCase {
    private func event(_ line: String) -> EngineLogBridge.LiveSourceEvent? {
        EngineLogBridge.liveSourceEvent(in: line)
    }

    func testReadsAVideoHole() {
        let line = "[VideoPacketProgress] event=gap route=native previous=751.944 dts=755.984 gap=4.040 cadence=0.040"
        XCTAssertEqual(event(line), .videoGap(4.04))
    }

    func testReadsAnOutageAndTheResumption() {
        XCTAssertEqual(event("[HLSVideoEngine] #446 source stopped delivering (no segment finalized for 17.0s, TARGETDURATION 10s); withdrawing CAN-BLOCK-RELOAD"),
                       .sourceStopped)
        XCTAssertEqual(event("[VideoSegmentProvider] #446 the source stopped delivering with the consumer at 72 of 73 (quiet 19.45s)"),
                       .sourceStopped)
        XCTAssertEqual(event("[HLSSegmentProducer] live seg-74 finalized: start=740.000s dur=16.000s sound=740.016..755.995s"),
                       .segmentCut)
    }

    func testIgnoresOtherLines() {
        XCTAssertNil(event("[VideoPacketProgress] event=gap route=software previous=1.000 dts=5.000 gap=4.000 cadence=0.040"))
        XCTAssertNil(event("[VideoPacketProgress] event=gap route=native gap=x"))
        XCTAssertNil(event("[VideoSegmentProvider] #446 the source has missed its cadence (quiet 19.45s, it delivers every 15.15s)"))
        XCTAssertNil(event("[VideoSegmentProvider] #446 the source is cutting again; the window is live once more"))
    }

    func testHorizonCoversHoldBackAndOneSegment() {
        // Channel 5 HD (2026-12-14): TARGETDURATION 10 s, holes logged with the playhead at 736.2 s
        // ended at 763.3 s and 769.0 s on the session axis; 736.2 + 45 = 781.2 passes both.
        XCTAssertEqual(LiveOutageResync.horizon(targetDuration: 10), 45)
        XCTAssertEqual(LiveOutageResync.horizon(targetDuration: nil), 45)
        XCTAssertEqual(LiveOutageResync.horizon(targetDuration: 0), 45)
        XCTAssertEqual(LiveOutageResync.horizon(targetDuration: 6), 29)
    }

    func testGapRangeSkipsLostFramesAndTimestampBreaks() {
        XCTAssertFalse(LiveOutageResync.gapRange.contains(0.08))
        XCTAssertTrue(LiveOutageResync.gapRange.contains(2.04))
        XCTAssertFalse(LiveOutageResync.gapRange.contains(347))
    }
}
