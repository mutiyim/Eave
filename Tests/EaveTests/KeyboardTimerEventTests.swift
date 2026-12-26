import AppKit
import XCTest
@testable import Eave

final class PinnedIslandTests: XCTestCase {
    func testAPointerElsewhereLeavesAKeyboardOpenedIslandOpen() {
        var opening = IslandOpening()
        opening.opened(byKeyboard: true)
        XCTAssertTrue(opening.staysOpen(inside: false))
        XCTAssertTrue(opening.isPinned)
    }

    func testLeavingAfterAVisitClosesIt() {
        var opening = IslandOpening()
        opening.opened(byKeyboard: true)
        XCTAssertTrue(opening.staysOpen(inside: true))
        XCTAssertFalse(opening.staysOpen(inside: false))
    }

    func testAHoverOpenedIslandIsNotPinned() {
        var opening = IslandOpening()
        opening.opened(byKeyboard: true)
        opening.closed()
        XCTAssertFalse(opening.isPinned)
        opening.opened()
        XCTAssertFalse(opening.staysOpen(inside: false))
    }
}

final class TimerLengthTests: XCTestCase {
    func testStepsGrowWithTheLengthAndRetraceThemselves() {
        var up = [1]
        while let next = Optional(TimerLength.longer(than: up.last!)), next != up.last { up.append(next) }
        XCTAssertEqual(up.last, 180)
        XCTAssertTrue(Set([9, 10, 15, 60, 75]).isSubset(of: up))
        var down = [180]
        while let next = Optional(TimerLength.shorter(than: down.last!)), next != down.last { down.append(next) }
        XCTAssertEqual(down, up.reversed())
    }

    func testNewSettingsPersistAndBadLengthsAreClamped() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.customTimerMinutes, 15)
        XCTAssertTrue(store.keyboardShortcut)
        store.customTimerMinutes = 45
        store.keyboardShortcut = false
        XCTAssertEqual(SettingsStore(defaults: defaults).customTimerMinutes, 45)
        XCTAssertFalse(SettingsStore(defaults: defaults).keyboardShortcut)
        defaults.set(9999, forKey: "settings.customTimerMinutes")
        XCTAssertEqual(SettingsStore(defaults: defaults).customTimerMinutes, 180)
    }
}

final class EventAnnouncerTests: XCTestCase {
    func testAnEventIsNamedWhenNearAndWhenItStarts() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        func event(_ id: String) -> CalendarEvent {
            CalendarEvent(id: id, title: "Event", start: start, end: start.addingTimeInterval(1800),
                          isAllDay: false, color: .red, location: nil, joinURL: nil)
        }
        var announcer = EventAnnouncer()
        XCTAssertTrue(announcer.shouldAnnounce(event("a"), at: start.addingTimeInterval(-600)))
        XCTAssertFalse(announcer.shouldAnnounce(event("a"), at: start.addingTimeInterval(-300)))
        XCTAssertTrue(announcer.shouldAnnounce(event("b"), at: start.addingTimeInterval(-300)))
        XCTAssertTrue(announcer.shouldAnnounce(event("a"), at: start))
        XCTAssertFalse(announcer.shouldAnnounce(event("a"), at: start.addingTimeInterval(60)))
    }
}
