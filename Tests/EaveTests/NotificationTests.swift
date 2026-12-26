import XCTest
@testable import Eave

final class SeenBannersTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let first = "460EE8A7-F21C-40D7-8D34-748262E738CA"
    private let second = "890FF223-4984-41A6-A114-B75B41A79DD9"

    func testABannerIsReportedOnceWhileItStaysOnScreen() {
        var seen = SeenBanners()
        XCTAssertTrue(seen.isNew(id: first, content: "Deniz|OK", at: start))
        for second in 1...5 {
            XCTAssertFalse(seen.isNew(id: first, content: "Deniz|OK", at: start.addingTimeInterval(Double(second))))
        }
    }

    func testTheSameTextSentAgainIsNew() {
        var seen = SeenBanners()
        XCTAssertTrue(seen.isNew(id: first, content: "Deniz|OK", at: start))
        XCTAssertTrue(seen.isNew(id: second, content: "Deniz|OK", at: start.addingTimeInterval(2)))
    }

    func testAnUpdatedNotificationIsNew() {
        var seen = SeenBanners()
        XCTAssertTrue(seen.isNew(id: first, content: "Chat|1 message", at: start))
        XCTAssertTrue(seen.isNew(id: first, content: "Chat|2 messages", at: start.addingTimeInterval(2)))
    }

    func testWithoutAUniqueIDTheTextDecidesForTenMinutes() {
        for id in [nil, "banner"] {
            var seen = SeenBanners()
            XCTAssertTrue(seen.isNew(id: id, content: "Deniz|OK", at: start))
            seen.prune(at: start.addingTimeInterval(599))
            XCTAssertFalse(seen.isNew(id: id, content: "Deniz|OK", at: start.addingTimeInterval(599)))
            seen.prune(at: start.addingTimeInterval(1200))
            XCTAssertTrue(seen.isNew(id: id, content: "Deniz|OK", at: start.addingTimeInterval(1200)))
        }
    }

    func testAnIDIsRememberedForADay() {
        var seen = SeenBanners()
        XCTAssertTrue(seen.isNew(id: first, content: "Deniz|OK", at: start))
        seen.prune(at: start.addingTimeInterval(3600))
        XCTAssertFalse(seen.isNew(id: first, content: "Deniz|OK", at: start.addingTimeInterval(3600)))
        seen.prune(at: start.addingTimeInterval(3600 + 86400))
        XCTAssertTrue(seen.isNew(id: first, content: "Deniz|OK", at: start.addingTimeInterval(3600 + 86400)))
    }
}

final class MutedAppsTests: XCTestCase {
    private func item(_ bundleID: String?) -> NotificationItem {
        NotificationItem(appName: "App", bundleID: bundleID, icon: nil, title: "Title", body: "", date: Date(), element: nil)
    }

    func testMutedAppsPersistAndCanBeUnmuted() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        XCTAssertTrue(SettingsStore(defaults: defaults).mutedApps.isEmpty)
        SettingsStore(defaults: defaults).mutedApps["net.whatsapp.WhatsApp"] = "WhatsApp"
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.mutedApps, ["net.whatsapp.WhatsApp": "WhatsApp"])
        reloaded.mutedApps["net.whatsapp.WhatsApp"] = nil
        XCTAssertTrue(SettingsStore(defaults: defaults).mutedApps.isEmpty)
    }

    func testMutingRemovesOnlyThatAppsNotifications() {
        let service = NotificationService(polls: false)
        let muted = item("a"), other = item("b"), unknown = item(nil)
        service.setPreview(history: [muted, other, unknown], active: muted)
        service.setMuted(["a"])
        XCTAssertEqual(service.history, [other, unknown])
        XCTAssertNil(service.active)
    }

    func testAMutedAppsNotificationIsNotShown() {
        let service = NotificationService(polls: false)
        service.setMuted(["a"])
        service.post(item("a"))
        XCTAssertTrue(service.history.isEmpty)
        XCTAssertNil(service.active)
        let unknown = item(nil)
        service.post(unknown)
        XCTAssertEqual(service.history, [unknown])
        service.setMuted([])
        let back = item("a")
        service.post(back)
        XCTAssertEqual(service.active, back)
    }
}
