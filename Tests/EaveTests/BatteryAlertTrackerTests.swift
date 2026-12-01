import XCTest
@testable import Eave

final class BatteryAlertTrackerTests: XCTestCase {
    func testFirstObservationIsSilent() {
        var t = BatteryAlertTracker()
        XCTAssertNil(t.observe(level: 15, isPluggedIn: false))
    }

    func testPlugIn() {
        var t = BatteryAlertTracker()
        _ = t.observe(level: 80, isPluggedIn: false)
        XCTAssertEqual(t.observe(level: 80, isPluggedIn: true), .charging(level: 80))
    }

    func testUnplug() {
        var t = BatteryAlertTracker()
        _ = t.observe(level: 80, isPluggedIn: true)
        XCTAssertEqual(t.observe(level: 80, isPluggedIn: false), .unplugged(level: 80))
    }

    func testLowCrossingOnce() {
        var t = BatteryAlertTracker()
        _ = t.observe(level: 21, isPluggedIn: false)
        XCTAssertNil(t.observe(level: 20, isPluggedIn: false))
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: false), .lowBattery(level: 19))
        XCTAssertNil(t.observe(level: 18, isPluggedIn: false))
    }

    func testRearmAfterCharge() {
        var t = BatteryAlertTracker()
        _ = t.observe(level: 21, isPluggedIn: false)
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: false), .lowBattery(level: 19))
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: true), .charging(level: 19))
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: false), .unplugged(level: 19))
        XCTAssertEqual(t.observe(level: 18, isPluggedIn: false), .lowBattery(level: 18))
    }

    func testRearmAt20() {
        var t = BatteryAlertTracker()
        _ = t.observe(level: 21, isPluggedIn: false)
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: false), .lowBattery(level: 19))
        XCTAssertNil(t.observe(level: 20, isPluggedIn: false))
        XCTAssertEqual(t.observe(level: 19, isPluggedIn: false), .lowBattery(level: 19))
    }

    func testLaunchLowNoAlert() {
        var t = BatteryAlertTracker()
        XCTAssertNil(t.observe(level: 10, isPluggedIn: false))
        XCTAssertNil(t.observe(level: 9, isPluggedIn: false))
    }

    func testUnplugAndLowInOneObservation() {
        var t = BatteryAlertTracker()
        XCTAssertNil(t.observe(level: 25, isPluggedIn: true))
        XCTAssertEqual(t.observe(level: 15, isPluggedIn: false), .unplugged(level: 15))
        XCTAssertEqual(t.observe(level: 14, isPluggedIn: false), .lowBattery(level: 14))
    }
}
