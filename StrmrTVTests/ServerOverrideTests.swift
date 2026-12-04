@testable import StrmrTV
import XCTest

final class ServerOverrideTests: XCTestCase {
    func testDeviceThenServerThenDefault() {
        XCTAssertEqual(ServerOverride.resolve(false, server: true, default: true), false)
        XCTAssertEqual(ServerOverride.resolve(nil, server: false, default: true), false)
        XCTAssertEqual(ServerOverride.resolve(Bool?.none, server: nil, default: true), true)
        XCTAssertEqual(ServerOverride.resolve(nil, server: "swap", default: ShelfTransition.slide), .swap)
        XCTAssertEqual(ServerOverride.resolve(nil, server: "bogus", default: ShelfTransition.slide), .slide)
    }

    func testMergePrefersDevice() {
        let merged = ServerOverride.merge(["a": ShelfStyle.poster], server: ["a": "landscape", "b": "landscape", "c": "x"],
                                          ShelfStyle.init(rawValue:))
        XCTAssertEqual(merged, ["a": .poster, "b": .landscape])
    }

    func testDecodeToleratesMissingClientUI() throws {
        let old = ProfileUIValues.decode(Data(#"{"liveTV":{"selectedCategories":["News"]},"display":{}}"#.utf8))
        XCTAssertEqual(old?.liveCategories, ["News"])
        XCTAssertNil(old?.clientUI.showClock)
        let new = ProfileUIValues.decode(Data(#"{"clientUI":{"showClock":false,"navigationTabOrder":[]},"homeShelves":{"mobileTopShelfMode":"disabled"}}"#.utf8))
        XCTAssertEqual(new?.clientUI.showClock, false)
        XCTAssertEqual(new?.clientUI.navigationTabOrder, [])
        XCTAssertEqual(new?.mobileTopCarousel, false)
    }

    func testAppStorageDefaults() {
        var ui = ClientUISettings()
        ui.liveGuidePreview = "largest"
        let values = ProfileUISettingsStore.appStorageDefaults(ui)
        XCTAssertEqual(values["live.guidePreview"] as? Bool, true)
        XCTAssertEqual(values["live.guidePreviewLargest"] as? Bool, true)
        XCTAssertEqual(values["live.mode"] as? String, "guide")
    }
}
