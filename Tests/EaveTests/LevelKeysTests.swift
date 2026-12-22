import AppKit
import XCTest
@testable import Eave

final class LevelKeysTests: XCTestCase {
    private func event(_ code: Int, state: Int, repeats: Bool = false) -> LevelKeyEvent? {
        LevelKeyEvent(subtype: 8, data1: code << 16 | state << 8 | (repeats ? 1 : 0))
    }

    func testDecodesOnlyLevelKeys() {
        XCTAssertEqual(event(0, state: 0xA), LevelKeyEvent(key: .volumeUp, isDown: true, isRepeat: false))
        XCTAssertEqual(event(1, state: 0xA, repeats: true), LevelKeyEvent(key: .volumeDown, isDown: true, isRepeat: true))
        XCTAssertEqual(event(2, state: 0xB), LevelKeyEvent(key: .brightnessUp, isDown: false, isRepeat: false))
        XCTAssertEqual(event(3, state: 0xA)?.key, .brightnessDown)
        XCTAssertEqual(event(7, state: 0xA)?.key, .mute)
        // Caps lock, power, play, next, previous, keyboard backlight.
        for code in [4, 6, 16, 17, 18, 19, 20, 21, 22, 23] { XCTAssertNil(event(code, state: 0xA)) }
        XCTAssertNil(event(0, state: 0))
        XCTAssertNil(LevelKeyEvent(subtype: 7, data1: 0xA00))
    }

    /// The route the tap uses, with an event that is built here and never posted.
    func testDecodesARealEvent() throws {
        let made = try XCTUnwrap(NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [.shift, .option],
                                                    timestamp: 0, windowNumber: 0, context: nil,
                                                    subtype: 8, data1: 1 << 16 | 0xA << 8, data2: -1)?.cgEvent)
        XCTAssertEqual(made.type.rawValue, 14)
        XCTAssertEqual(LevelKeyModifiers(made.flags), .shiftOption)
        let event = try XCTUnwrap(NSEvent(cgEvent: made))
        XCTAssertEqual(LevelKeyEvent(subtype: Int(event.subtype.rawValue), data1: event.data1),
                       LevelKeyEvent(key: .volumeDown, isDown: true, isRepeat: false))
    }

    func testModifiers() {
        XCTAssertEqual(LevelKeyModifiers([]), LevelKeyModifiers.none)
        XCTAssertEqual(LevelKeyModifiers([.maskSecondaryFn, .maskAlphaShift]), LevelKeyModifiers.none)
        XCTAssertEqual(LevelKeyModifiers(.maskShift), .shift)
        XCTAssertEqual(LevelKeyModifiers([.maskShift, .maskAlternate]), .shiftOption)
        for flags: CGEventFlags in [.maskAlternate, .maskCommand, .maskControl, [.maskShift, .maskControl],
                                    [.maskShift, .maskAlternate, .maskCommand]] {
            XCTAssertNil(LevelKeyModifiers(flags))
        }
        XCTAssertTrue(LevelKeyModifiers.shiftOption.isFine)
        XCTAssertFalse(LevelKeyModifiers.shift.isFine)
    }

    func testFeedbackFollowsSettingAndShiftInverts() {
        XCTAssertFalse(LevelKeyModifiers.none.playsFeedback(systemSetting: false))
        XCTAssertTrue(LevelKeyModifiers.none.playsFeedback(systemSetting: true))
        XCTAssertTrue(LevelKeyModifiers.shift.playsFeedback(systemSetting: false))
        XCTAssertFalse(LevelKeyModifiers.shift.playsFeedback(systemSetting: true))
        XCTAssertFalse(LevelKeyModifiers.shiftOption.playsFeedback(systemSetting: false))
    }

    func testSteps() {
        XCTAssertEqual(LevelStep.next(from: 0.5, up: true, fine: false), 9.0 / 16)
        XCTAssertEqual(LevelStep.next(from: 0.5, up: false, fine: false), 7.0 / 16)
        XCTAssertEqual(LevelStep.next(from: 0.5, up: true, fine: true), 33.0 / 64)
        XCTAssertEqual(LevelStep.next(from: 1, up: true, fine: false), 1)
        XCTAssertEqual(LevelStep.next(from: 0.01, up: false, fine: false), 0)
        // A device that rounds a little down must not hold the level in place.
        XCTAssertEqual(LevelStep.next(from: 0.4987, up: true, fine: false), 9.0 / 16)
        var value = 0.0
        for _ in 0..<16 { value = LevelStep.next(from: value, up: true, fine: false) }
        XCTAssertEqual(value, 1)
    }

    func testAccessPerKey() {
        // An output without a mute switch: volume is ours, mute is not.
        let access = LevelAccess(volume: true, mute: false, brightness: false)
        XCTAssertTrue(access.allows(.volumeUp))
        XCTAssertTrue(access.allows(.volumeDown))
        XCTAssertFalse(access.allows(.mute))
        XCTAssertFalse(access.allows(.brightnessUp))
        XCTAssertFalse(LevelAccess().allows(.volumeUp))
    }

    func testPressIsTreatedTheSameFromDownToUp() {
        let down = LevelKeyEvent(key: .volumeUp, isDown: true, isRepeat: false)
        let again = LevelKeyEvent(key: .volumeUp, isDown: true, isRepeat: true)
        let up = LevelKeyEvent(key: .volumeUp, isDown: false, isRepeat: false)
        var presses = LevelKeyPresses()

        // Taken, then the device goes away: still swallowed to the end, without acting.
        XCTAssertTrue(presses.handle(down, canPerform: true) == (true, true))
        XCTAssertTrue(presses.handle(again, canPerform: true) == (true, true))
        XCTAssertTrue(presses.handle(again, canPerform: false) == (true, false))
        XCTAssertTrue(presses.handle(up, canPerform: false) == (true, false))
        // The next press goes to macOS, and stays there even if Eave could act again.
        XCTAssertTrue(presses.handle(down, canPerform: false) == (false, false))
        XCTAssertTrue(presses.handle(again, canPerform: true) == (false, false))
        XCTAssertTrue(presses.handle(up, canPerform: true) == (false, false))
        // A key up that was never seen doesn't bind the next press.
        _ = presses.handle(down, canPerform: true)
        XCTAssertTrue(presses.handle(down, canPerform: false) == (false, false))
        // After a reset (tap was disabled) the rest of the press passes through.
        _ = presses.handle(down, canPerform: true)
        presses.reset()
        XCTAssertTrue(presses.handle(up, canPerform: true) == (false, false))
    }

    func testHeldMuteTogglesOnce() {
        var presses = LevelKeyPresses()
        XCTAssertTrue(presses.handle(.init(key: .mute, isDown: true, isRepeat: false), canPerform: true) == (true, true))
        XCTAssertTrue(presses.handle(.init(key: .mute, isDown: true, isRepeat: true), canPerform: true) == (true, false))
    }

    func testBrightnessTarget() {
        XCTAssertEqual(DisplayBrightness.target(among: [(1, true, true)]), 1)
        XCTAssertEqual(DisplayBrightness.target(among: [(2, false, false), (1, true, true)]), 1)
        XCTAssertNil(DisplayBrightness.target(among: []))
        XCTAssertNil(DisplayBrightness.target(among: [(1, true, false)]))
        XCTAssertNil(DisplayBrightness.target(among: [(2, false, true)]))
        // macOS has to choose between two adjustable displays.
        XCTAssertNil(DisplayBrightness.target(among: [(1, true, true), (2, false, true)]))
    }

    func testReadingSymbolAndPercent() {
        XCTAssertEqual(LevelReading(kind: .volume, value: 0).symbol, "speaker.fill")
        XCTAssertEqual(LevelReading(kind: .volume, value: 0.2).symbol, "speaker.wave.1.fill")
        XCTAssertEqual(LevelReading(kind: .volume, value: 0.5).symbol, "speaker.wave.2.fill")
        XCTAssertEqual(LevelReading(kind: .volume, value: 1).symbol, "speaker.wave.3.fill")
        XCTAssertEqual(LevelReading(kind: .volume, value: 1, isMuted: true).symbol, "speaker.slash.fill")
        XCTAssertEqual(LevelReading(kind: .brightness, value: 0.1).symbol, "sun.min.fill")
        XCTAssertEqual(LevelReading(kind: .volume, value: 9.0 / 16).percent, 56)
    }

    func testActivityIdStaysTheSameWhileTheLevelMoves() {
        let low = CompactActivity.level(LevelReading(kind: .volume, value: 0.1))
        let muted = CompactActivity.level(LevelReading(kind: .volume, value: 0.9, isMuted: true))
        XCTAssertEqual(low.id, muted.id)
        XCTAssertNotEqual(low.id, CompactActivity.level(LevelReading(kind: .brightness, value: 0.1)).id)
    }
}
