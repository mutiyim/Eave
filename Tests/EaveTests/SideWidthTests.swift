import XCTest
@testable import Eave

@MainActor
final class SideWidthTests: XCTestCase {
    func testDefault() {
        let w = NotchViewModel.sideWidths(base: 64, notchWidth: 185, panelWidth: 640)
        XCTAssertEqual(w.compact, 64)
        XCTAssertEqual(w.notification, 130)
    }

    func testSmall() {
        let w = NotchViewModel.sideWidths(base: 40, notchWidth: 185, panelWidth: 640)
        XCTAssertEqual(w.compact, 40)
        XCTAssertEqual(w.notification, 81)
    }

    func testLargeFitsPanel() {
        let w = NotchViewModel.sideWidths(base: 120, notchWidth: 185, panelWidth: 640)
        XCTAssertEqual(w.notification, 221.5, accuracy: 0.001)
        XCTAssertLessThanOrEqual(185 + 2 * w.notification + 12, 640)
    }
}
