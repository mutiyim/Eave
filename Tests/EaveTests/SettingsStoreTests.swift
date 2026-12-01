import XCTest
@testable import Eave

final class SettingsStoreTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    func testDefaults() {
        let store = SettingsStore(defaults: makeDefaults())
        XCTAssertEqual(store.compactSideWidth, 64)
        XCTAssertEqual(store.displayMode, .main)
        XCTAssertTrue(store.hideInFullScreen)
    }

    func testDisplayModeAndFullScreenPersist() {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        store.displayMode = .active
        store.hideInFullScreen = false
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.displayMode, .active)
        XCTAssertFalse(reloaded.hideInFullScreen)
    }

    func testUnknownDisplayModeFallsBackToMain() {
        let defaults = makeDefaults()
        defaults.set("bogus", forKey: "settings.displayMode")
        XCTAssertEqual(SettingsStore(defaults: defaults).displayMode, .main)
    }

    func testClampsWidth() {
        let store = SettingsStore(defaults: makeDefaults())
        store.compactSideWidth = 10
        XCTAssertEqual(store.compactSideWidth, 40)
        store.compactSideWidth = 500
        XCTAssertEqual(store.compactSideWidth, 120)
    }

    func testPersistsClampedWidth() {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        store.compactSideWidth = 500
        XCTAssertEqual(SettingsStore(defaults: defaults).compactSideWidth, 120)
    }

    func testPersists() {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        store.compactSideWidth = 90
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.compactSideWidth, 90)
    }

    func testInMemoryDoesNotPersist() {
        let key = "settings.compactSideWidth"
        let before = UserDefaults.standard.object(forKey: key) as? Double
        let store = SettingsStore(defaults: nil)
        store.compactSideWidth = 90
        XCTAssertEqual(store.compactSideWidth, 90)
        let after = UserDefaults.standard.object(forKey: key) as? Double
        XCTAssertEqual(before, after)
    }
}
