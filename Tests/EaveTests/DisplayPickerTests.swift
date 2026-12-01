import XCTest
@testable import Eave

final class DisplayPickerTests: XCTestCase {
    func testMainPicksFirst() {
        XCTAssertEqual(DisplayPicker.pick(mode: .main, screenIDs: [1, 2], pointerScreenID: 2, currentID: nil), 1)
    }

    func testActiveFollowsPointer() {
        XCTAssertEqual(DisplayPicker.pick(mode: .active, screenIDs: [1, 2], pointerScreenID: 2, currentID: 1), 2)
    }

    func testActiveKeepsCurrentWithoutPointer() {
        XCTAssertEqual(DisplayPicker.pick(mode: .active, screenIDs: [1, 2], pointerScreenID: nil, currentID: 2), 2)
    }

    func testCurrentGoneFallsBackToFirst() {
        XCTAssertEqual(DisplayPicker.pick(mode: .active, screenIDs: [1], pointerScreenID: nil, currentID: 2), 1)
    }

    func testUnknownPointerIgnored() {
        XCTAssertEqual(DisplayPicker.pick(mode: .active, screenIDs: [1, 2], pointerScreenID: 9, currentID: 2), 2)
    }

    func testEmpty() {
        XCTAssertNil(DisplayPicker.pick(mode: .active, screenIDs: [], pointerScreenID: 1, currentID: 1))
    }
}
