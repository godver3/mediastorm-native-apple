import XCTest
@testable import StrmrTV

/// Which cell up / down in the guide lands on: the one covering the start of the cell it left.
final class LiveGuideCellTests: XCTestCase {
    private let from = Date(timeIntervalSince1970: 1_800_000_000)

    private func cell(_ start: Double, _ end: Double) -> GuideCell {
        let start = from.addingTimeInterval(start * 60)
        return GuideCell(id: GuideCellID(channel: "a", start: start), program: nil, start: start,
                         end: from.addingTimeInterval(end * 60))
    }

    func testALongCellGoesToTheFirstOfTheShortOnes() {
        let row = [cell(0, 60), cell(60, 90), cell(90, 120)]
        XCTAssertEqual(GuideCell.at(from, in: row)?.id, row[0].id)
    }

    func testAStartInsideAnEarlierCellGoesToThatCell() {
        let row = [cell(0, 60), cell(60, 120)]
        XCTAssertEqual(GuideCell.at(from.addingTimeInterval(30 * 60), in: row)?.id, row[0].id)
        XCTAssertEqual(GuideCell.at(from.addingTimeInterval(60 * 60), in: row)?.id, row[1].id)
    }

    func testATimeOutsideTheRowHasNoCell() {
        XCTAssertNil(GuideCell.at(from.addingTimeInterval(120 * 60), in: [cell(0, 120)]))
    }
}
