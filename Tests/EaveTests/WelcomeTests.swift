import AppKit
import XCTest
@testable import Eave

final class WelcomeTests: XCTestCase {
    func testTheGuideIsForNewUsersNotForUpdates() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        XCTAssertTrue(LaunchAtLoginService.isFirstLaunch(defaults))
        // What every version since 0.1.0 has stored on its first run.
        defaults.set(true, forKey: "launchAtLogin.configured")
        XCTAssertFalse(LaunchAtLoginService.isFirstLaunch(defaults))
    }

    /// A misspelled SF Symbol draws nothing and fails silently.
    func testTheGuidesSymbolsExist() {
        for name in ["checkmark.circle.fill", "cursorarrow.rays", "hand.draw", "keyboard", "tray.and.arrow.down",
                     "bell.badge", "calendar", "slider.horizontal.3", "drop.fill"] {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    }
}
