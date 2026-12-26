import XCTest
@testable import Eave

final class IslandLayoutTests: XCTestCase {
    func testOnlyShortNotificationsStandBesideTheNotch() {
        func fits(_ title: String, _ body: String, _ side: CGFloat, badge: Bool = false) -> Bool {
            IslandLayout.fitsBesideNotch(title: title, body: body, side: side, badges: badge ? 1 : 0)
        }
        XCTAssertTrue(fits("Ada", "OK!", 81))
        XCTAssertFalse(fits("Ada", "OK!", 70, badge: true))
        XCTAssertFalse(fits("Ada", "Are we still on for lunch?", 81))
        XCTAssertFalse(fits("Someone with a long name", "OK!", 81))
        XCTAssertTrue(fits("Ada", "Are we still on?", 130))
        XCTAssertFalse(fits("Ada", "a\nb", 200))
    }

    func testABannerGrowsWithItsTextAndThenWraps() {
        func banner(_ subtitle: String, strip: CGFloat = 277) -> (width: CGFloat, lines: Int) {
            IslandLayout.banner(title: "Title", subtitle: subtitle, strip: strip, maxLines: 2)
        }
        XCTAssertEqual(banner("Short").width, 320)
        let middle = banner(String(repeating: "word ", count: 12))
        XCTAssertTrue((321..<420).contains(middle.width))
        XCTAssertEqual(middle.lines, 1)
        XCTAssertEqual(banner(String(repeating: "word ", count: 40)).width, 420)
        XCTAssertEqual(banner(String(repeating: "word ", count: 40)).lines, 2)
        XCTAssertEqual(banner("Short", strip: 437).width, 437)
    }

    func testACountdownKeepsItsWidth() {
        XCTAssertEqual(IslandLayout.width("11:11", IslandLayout.stripFont), IslandLayout.width("08:48", IslandLayout.stripFont))
    }
}
