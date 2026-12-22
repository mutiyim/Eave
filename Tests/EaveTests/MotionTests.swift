import XCTest
@testable import Eave

final class MotionTests: XCTestCase {
    @MainActor
    func testTabSidesFollowHeaderOrder() {
        typealias Tab = NotchViewModel.Tab
        XCTAssertEqual(Tab.displayOrder, [.home, .shelf, .notifications, .calendar, .timer, .mixer])
        XCTAssertEqual(Set(Tab.displayOrder), Set(Tab.allCases))
        XCTAssertEqual(Tab.timer.side(of: .timer), 0)
        XCTAssertEqual(Tab.home.side(of: .timer), -1)
        XCTAssertEqual(Tab.shelf.side(of: .home), 1)
        // Mixer is declared before calendar but shown after it.
        XCTAssertEqual(Tab.mixer.side(of: .calendar), 1)
    }

    func testTimerProgressFromDate() {
        let timer = TimerService()
        XCTAssertEqual(timer.progress(at: Date()), 0)

        timer.start(minutes: 1)
        let now = Date()
        XCTAssertEqual(timer.progress(at: now), 1, accuracy: 0.01)
        XCTAssertEqual(timer.progress(at: now.addingTimeInterval(30.5)), 29.5 / 60, accuracy: 0.01)
        XCTAssertEqual(timer.progress(at: now.addingTimeInterval(90)), 0)

        // Paused: the date no longer matters.
        timer.pause()
        XCTAssertEqual(timer.progress(at: now.addingTimeInterval(30)), 1, accuracy: 0.01)
        timer.stop()
    }

    func testCoverFallback() {
        XCTAssertTrue(MediaService.shouldDropCover(requested: "b", current: "b", shown: "a"))
        XCTAssertFalse(MediaService.shouldDropCover(requested: "b", current: "b", shown: "b"))
        // A timeout for an old track must not touch the newer one.
        XCTAssertFalse(MediaService.shouldDropCover(requested: "b", current: "c", shown: "a"))
    }
}
