import CoreGraphics
import XCTest
@testable import Eave

final class FullScreenCheckTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func testExactMatch() {
        XCTAssertTrue(FullScreenCheck.covers(windowBounds: [screen], screenBounds: screen, topInset: 0))
    }

    func testHalfPointOffStillCovers() {
        let w = CGRect(x: 0.5, y: -0.5, width: 1511.5, height: 982.5)
        XCTAssertTrue(FullScreenCheck.covers(windowBounds: [w], screenBounds: screen, topInset: 0))
    }

    func testMaximizedBelowMenuBarDoesNotCover() {
        let w = CGRect(x: 0, y: 38, width: 1512, height: 944)
        XCTAssertFalse(FullScreenCheck.covers(windowBounds: [w], screenBounds: screen, topInset: 0))
    }

    func testWindowOnOtherScreenDoesNotCover() {
        let other = CGRect(x: 1512, y: 0, width: 1512, height: 982)
        XCTAssertFalse(FullScreenCheck.covers(windowBounds: [other], screenBounds: screen, topInset: 0))
    }

    func testEmptyDoesNotCover() {
        XCTAssertFalse(FullScreenCheck.covers(windowBounds: [], screenBounds: screen, topInset: 0))
    }

    func testBelowNotchMatches() {
        let w = CGRect(x: 0, y: 37, width: 1512, height: 945)
        XCTAssertTrue(FullScreenCheck.covers(windowBounds: [w], screenBounds: screen, topInset: 37))
    }

    func testBelowNotchWithoutInsetFails() {
        let w = CGRect(x: 0, y: 37, width: 1512, height: 945)
        XCTAssertFalse(FullScreenCheck.covers(windowBounds: [w], screenBounds: screen, topInset: 0))
    }

    func testMenuBarVisible() {
        let bar = CGRect(x: 0, y: 0, width: 1512, height: 37)
        XCTAssertTrue(FullScreenCheck.menuBarVisible(menuBarBounds: [bar], screenBounds: screen))
    }

    func testMenuBarOnOtherScreen() {
        let bar = CGRect(x: 1512, y: 0, width: 1512, height: 37)
        XCTAssertFalse(FullScreenCheck.menuBarVisible(menuBarBounds: [bar], screenBounds: screen))
    }

    func testNarrowStatusItemIsNotMenuBar() {
        let item = CGRect(x: 1000, y: 0, width: 30, height: 37)
        XCTAssertFalse(FullScreenCheck.menuBarVisible(menuBarBounds: [item], screenBounds: screen))
    }

    func testNoMenuBar() {
        XCTAssertFalse(FullScreenCheck.menuBarVisible(menuBarBounds: [], screenBounds: screen))
    }
}
