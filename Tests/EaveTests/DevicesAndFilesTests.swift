import CoreAudio
import XCTest
@testable import Eave

final class AudioDeviceTests: XCTestCase {
    private func device(_ uid: String, headphones: Bool = true) -> AudioDevice {
        AudioDevice(id: 1, uid: uid, name: uid, symbol: "headphones", isHeadphones: headphones)
    }

    func testOnlyHeadphonesConnectedLaterAreAnnounced() {
        var tracker = ConnectionTracker()
        let start = Date()
        XCTAssertNil(tracker.observe([device("old")], at: start))
        XCTAssertNil(tracker.observe([device("old"), device("tv", headphones: false)], at: start + 1))
        XCTAssertEqual(tracker.observe([device("old"), device("new")], at: start + 2)?.uid, "new")
        XCTAssertNil(tracker.observe([device("old"), device("new")], at: start + 3))
    }

    func testAQuickReconnectIsNotAnnouncedAgain() {
        var tracker = ConnectionTracker()
        let start = Date()
        _ = tracker.observe([device("a")], at: start)
        _ = tracker.observe([], at: start + 100) // here until now, though last read long ago
        XCTAssertNil(tracker.observe([device("a")], at: start + 103))
        _ = tracker.observe([], at: start + 200)
        XCTAssertEqual(tracker.observe([device("a")], at: start + 300)?.uid, "a")
    }

    func testSymbols() {
        func symbol(_ name: String, _ transport: UInt32, jack: Bool = false) -> String {
            AudioDevice.symbol(name: name, transport: transport, isJack: jack)
        }
        XCTAssertEqual(symbol("Ada's AirPods Pro", kAudioDeviceTransportTypeBluetooth), "airpodspro")
        XCTAssertEqual(symbol("WH-1000XM5", kAudioDeviceTransportTypeBluetooth), "headphones")
        XCTAssertEqual(symbol("External Headphones", kAudioDeviceTransportTypeBuiltIn, jack: true), "headphones")
        for (name, transport) in [("AirPods Max", kAudioDeviceTransportTypeBluetooth), ("AirPods", kAudioDeviceTransportTypeBluetooth),
                                  ("Mac", kAudioDeviceTransportTypeBuiltIn), ("TV", kAudioDeviceTransportTypeHDMI),
                                  ("Room", kAudioDeviceTransportTypeAirPlay), ("Box", kAudioDeviceTransportTypeUSB)] {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol(name, transport), accessibilityDescription: nil), name)
        }
    }

    func testBluetoothDetails() {
        let json = Data("""
        {"SPBluetoothDataType":[{"device_connected":[
          {"Pods":{"device_address":"AA:BB:CC:DD:EE:01","device_batteryLevelLeft":"80%","device_batteryLevelRight":"65%",
                   "device_batteryLevelCase":"10%","device_minorType":"Headphones"}},
          {"Box":{"device_address":"AA:BB:CC:DD:EE:02","device_minorType":"Speaker"}}]}]}
        """.utf8)
        XCTAssertEqual(BluetoothDetails.parse(json, uid: "AA-BB-CC-DD-EE-01:output"), BluetoothDetails(battery: 65))
        XCTAssertEqual(BluetoothDetails.parse(json, uid: "aa-bb-cc-dd-ee-02:output"), BluetoothDetails(battery: nil, isSpeaker: true))
        XCTAssertEqual(BluetoothDetails.parse(json, uid: "BuiltInHeadphoneOutputDevice"), BluetoothDetails())
        XCTAssertEqual(BluetoothDetails.parse(Data(), uid: "AA-BB-CC-DD-EE-01:output"), BluetoothDetails())
    }
}

final class LowBatteryTests: XCTestCase {
    func testWarnsOncePerLimitUntilCharged() {
        var tracker = LowBatteryTracker()
        XCTAssertEqual([40, 20, 18, 21, 19, 10, 9, 60, 15].map { tracker.observe($0, of: "a") },
                       [false, true, false, false, false, true, false, false, true])
        XCTAssertTrue(tracker.observe(5, of: "b"))
        XCTAssertFalse(tracker.observe(15, of: "b"))
    }

    func testOnlyBluetoothDevicesAreAsked() {
        XCTAssertEqual(BluetoothDetails.address("AA-BB-CC-DD-EE-01:output"), "aabbccddee01")
        XCTAssertNil(BluetoothDetails.address("BuiltInSpeakerDevice"))
        XCTAssertNil(BluetoothDetails.address("0123-4567-89ab:1"))
    }
}

final class CapsLockTests: XCTestCase {
    func testOnlyTheKeyChangingTheStateCounts() {
        var tracker = CapsLockTracker(isOn: false)
        XCTAssertEqual(tracker.observe(keyCode: 57, isOn: true), true)
        XCTAssertNil(tracker.observe(keyCode: 56, isOn: true)) // Shift
        XCTAssertNil(tracker.observe(keyCode: 57, isOn: true)) // released
        XCTAssertEqual(tracker.observe(keyCode: 57, isOn: false), false)
        XCTAssertNil(tracker.observe(keyCode: 57, isOn: false)) // switches the language instead
        XCTAssertNil(tracker.observe(keyCode: 56, isOn: true)) // changed unseen, in a password field
        XCTAssertEqual(tracker.observe(keyCode: 57, isOn: false), false)
    }
}

final class ReminderTests: XCTestCase {
    func testOrderAndOverdue() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let today = calendar.startOfDay(for: noon)
        func item(_ id: String, _ due: Date, time: Bool = true) -> ReminderItem {
            ReminderItem(id: id, title: id, due: due, hasTime: time, list: nil, color: .red)
        }
        let items = [item("old", today - 86_400 * 9), item("yesterday", today - 3_600), item("anytime", today, time: false),
                     item("evening", noon + 3_600), item("morning", noon - 3_600)]
        XCTAssertEqual(ReminderItem.sorted(items, at: noon).map(\.id), ["morning", "evening", "anytime", "yesterday", "old"])
        XCTAssertEqual(items.filter { $0.isOverdue(at: noon) }.map(\.id), ["old", "yesterday", "morning"])
    }
}

private final class FakeMicrophones: MicrophoneHardware {
    var controls: [String: MicrophoneControl]
    var defaultInput: String?
    var muted: Set<String> = []
    var volumes: [String: Double] = [:]
    var ignoresChanges = false

    init(_ controls: [String: MicrophoneControl], default uid: String) {
        self.controls = controls
        defaultInput = uid
    }

    var inputs: [String] { Array(controls.keys) }
    func control(of uid: String) -> MicrophoneControl { controls[uid] ?? .none }
    func isMuted(_ uid: String) -> Bool { muted.contains(uid) }
    func setMuted(_ on: Bool, _ uid: String) {
        if ignoresChanges { return }
        if on { muted.insert(uid) } else { muted.remove(uid) }
    }
    func volume(_ uid: String) -> Double { volumes[uid] ?? 1 }
    func setVolume(_ volume: Double, _ uid: String) { if !ignoresChanges { volumes[uid] = volume } }
}

final class MicrophoneTests: XCTestCase {
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    func testMutesEveryMicrophoneAndPutsEachBack() {
        let microphones = FakeMicrophones(["mac": .muteSwitch, "usb": .volume, "phone": .none], default: "mac")
        microphones.volumes["usb"] = 0.7
        let muter = MicrophoneMuter(hardware: microphones, defaults: defaults)
        XCTAssertTrue(muter.mute())
        XCTAssertEqual(microphones.muted, ["mac"])
        XCTAssertEqual(microphones.volumes["usb"], 0)
        XCTAssertTrue(muter.mute()) // again, as after a device change: must not store the zero
        muter.restore()
        XCTAssertEqual(microphones.muted, [])
        XCTAssertEqual(microphones.volumes["usb"], 0.7)
        XCTAssertFalse(muter.hasLeftovers)
    }

    /// Never say "off" while the microphone in use is live, and leave nothing changed.
    func testAMicrophoneThatCannotBeSilencedIsReported() {
        let microphones = FakeMicrophones(["mac": .muteSwitch, "phone": .none], default: "phone")
        XCTAssertFalse(MicrophoneMuter(hardware: microphones, defaults: defaults).mute())
        XCTAssertEqual(microphones.muted, [])

        let stubborn = FakeMicrophones(["mac": .muteSwitch], default: "mac")
        stubborn.ignoresChanges = true
        XCTAssertFalse(MicrophoneMuter(hardware: stubborn, defaults: defaults).mute())
    }

    func testAnotherRunPutsBackWhatACrashLeftOff() {
        let microphones = FakeMicrophones(["usb": .volume], default: "usb")
        microphones.volumes["usb"] = 0.4
        XCTAssertTrue(MicrophoneMuter(hardware: microphones, defaults: defaults).mute())
        let next = MicrophoneMuter(hardware: microphones, defaults: defaults)
        XCTAssertTrue(next.hasLeftovers)
        next.restore()
        XCTAssertEqual(microphones.volumes["usb"], 0.4)
    }

    func testAnUnpluggedMicrophoneIsPutBackWhenItReturns() {
        let microphones = FakeMicrophones(["mac": .muteSwitch, "usb": .volume], default: "mac")
        let muter = MicrophoneMuter(hardware: microphones, defaults: defaults)
        XCTAssertTrue(muter.mute())
        microphones.controls["usb"] = nil
        muter.restore()
        XCTAssertTrue(muter.hasLeftovers)
        microphones.controls["usb"] = .volume
        muter.restore()
        XCTAssertEqual(microphones.volumes["usb"], 1)
        XCTAssertFalse(muter.hasLeftovers)
    }
}

final class NewFilesTests: XCTestCase {
    private func file(_ inode: UInt64, _ name: String) -> (inode: UInt64, url: URL) { (inode, URL(fileURLWithPath: "/x/\(name)")) }
    private let verdict: (URL) -> NewFiles.Verdict = {
        $0.pathExtension == "part" ? .unfinished : $0.lastPathComponent.hasPrefix("good") ? .match : .other
    }

    func testOldAndRenamedFilesAreNotNew() {
        var files = NewFiles()
        let now = Date()
        XCTAssertEqual(files.look(at: [file(1, "good-old")], now: now, verdict: verdict), [])
        XCTAssertEqual(files.look(at: [file(1, "good-renamed"), file(2, "good-new")], now: now, verdict: verdict).map(\.lastPathComponent), ["good-new"])
        XCTAssertEqual(files.look(at: [file(1, "good-renamed"), file(2, "good-new")], now: now, verdict: verdict), [])
    }

    func testALongDownloadCountsOnceItHasItsFinalName() {
        var files = NewFiles()
        let now = Date()
        _ = files.look(at: [], now: now, verdict: verdict)
        XCTAssertEqual(files.look(at: [file(1, "good.part")], now: now, verdict: verdict), [])
        XCTAssertFalse(files.needsAnotherLook)
        XCTAssertEqual(files.look(at: [file(1, "good")], now: now + 3600, verdict: verdict).count, 1)
    }

    func testAMarkMayComeLateButNotTooLate() {
        var files = NewFiles()
        let now = Date()
        _ = files.look(at: [], now: now, verdict: verdict)
        _ = files.look(at: [file(1, "a"), file(2, "b")], now: now, verdict: verdict)
        XCTAssertTrue(files.needsAnotherLook)
        XCTAssertEqual(files.look(at: [file(1, "good"), file(2, "b")], now: now + 3, verdict: verdict).count, 1)
        _ = files.look(at: [file(2, "b")], now: now + 20, verdict: verdict)
        XCTAssertFalse(files.needsAnotherLook)
        XCTAssertEqual(files.look(at: [file(2, "good")], now: now + 21, verdict: verdict), [])
    }
}

@MainActor
final class FileMarkTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func make(_ name: String, _ attribute: String? = nil, _ value: String = "x") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(name.utf8).write(to: url) // two different pictures differ in size too
        if let attribute { XCTAssertEqual(setxattr(url.path, attribute, value, value.utf8.count, 0, 0), 0) }
        return url
    }

    func testVerdicts() throws {
        let mark = "com.apple.metadata:kMDItemIsScreenCapture"
        let screenshots = ScreenshotMarks()
        XCTAssertEqual(screenshots.verdict(try make("shot.png", mark)), .match)
        XCTAssertEqual(screenshots.verdict(try make(".shot.png", mark)), .unfinished)
        XCTAssertEqual(screenshots.verdict(try make("photo.png")), .other)

        let downloads = DownloadMarks(), quarantine = "com.apple.quarantine"
        XCTAssertEqual(downloads.verdict(try make("a.zip", quarantine, "0083;6b2ae70e;Safari;ID-1")), .match)
        XCTAssertEqual(downloads.verdict(try make("unpacked.txt", quarantine, "0083;6b2ae70e;Safari;ID-1")), .other)
        XCTAssertEqual(downloads.verdict(try make("b.crdownload", quarantine, "0083;6b2ae70e;Chrome;ID-2")), .unfinished)
        XCTAssertEqual(downloads.verdict(try make("mine.txt")), .other)
    }

    /// Dragging from the shelf back to the desktop makes a copy that carries the same marks.
    func testACopyIsNotNew() throws {
        func copy(_ url: URL, _ name: String) throws -> URL {
            let target = folder.appendingPathComponent(name)
            try FileManager.default.copyItem(at: url, to: target)
            return target
        }
        let screenshots = ScreenshotMarks()
        let shot = try make("shot.png", "com.apple.metadata:kMDItemIsScreenCapture")
        XCTAssertEqual(screenshots.verdict(shot), .match)
        XCTAssertEqual(screenshots.verdict(try copy(shot, "shot 2.png")), .other)
        let next = try make("next.png", "com.apple.metadata:kMDItemIsScreenCapture")
        try Data("another picture".utf8).write(to: next) // in place, so the mark stays
        XCTAssertEqual(screenshots.verdict(next), .match)

        // Some apps leave the id out of the quarantine mark.
        let downloads = DownloadMarks()
        let file = try make("a.pdf", "com.apple.quarantine", "0083;6b2ae70e;App;")
        XCTAssertEqual(downloads.verdict(file), .match)
        XCTAssertEqual(downloads.verdict(try copy(file, "a 2.pdf")), .other)
    }

    func testTheWatcherReportsANewScreenshotOnly() throws {
        _ = try make("old.png", "com.apple.metadata:kMDItemIsScreenCapture")
        let ready = expectation(description: "watching"), found = expectation(description: "found")
        let watcher = FolderWatcher(folder: folder, verdict: ScreenshotMarks().verdict, onNew: { urls in
            XCTAssertEqual(urls.map(\.lastPathComponent), ["newer.png"])
            found.fulfill()
        }, onBlocked: { XCTAssertFalse($0); ready.fulfill() })
        wait(for: [ready], timeout: 3)
        RunLoop.current.run(until: Date() + 0.3)
        _ = try make("newer.png", "com.apple.metadata:kMDItemIsScreenCapture")
        wait(for: [found], timeout: 5)
        watcher.stop()
    }

    func testTheShelfKeepsTheLastScreenshotsAndEverythingElse() throws {
        let shelf = ShelfStore(directory: folder.appendingPathComponent("shelf"))
        shelf.add([try make("mine.txt")])
        for index in 1...12 { XCTAssertEqual(shelf.addScreenshots([try make("s\(index).png")]), []) }
        XCTAssertEqual(shelf.items.map(\.name), ["mine.txt"] + (3...12).map { "s\($0).png" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("s1.png").path))
    }

    func testTheScreenshotFolder() {
        XCTAssertEqual(FileAlerts.screenshotFolder(nil).lastPathComponent, "Desktop")
        XCTAssertEqual(FileAlerts.screenshotFolder("~/Shots").path, NSHomeDirectory() + "/Shots")
    }
}
