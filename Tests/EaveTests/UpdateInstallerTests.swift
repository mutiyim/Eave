import CryptoKit
import Security
import XCTest
@testable import Eave

final class UpdateInstallerTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// A wrong hash here would lock every installed copy out of updates.
    func testTrustsTheReleaseCertificate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pem = try String(contentsOf: root.appendingPathComponent("scripts/release-cert.pem"), encoding: .utf8)
        let base64 = pem.split(separator: "\n").filter { !$0.hasPrefix("-----") }.joined()
        let certificate = try XCTUnwrap(Data(base64Encoded: base64))
        let hash = Insecure.SHA1.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hash, UpdateInstaller.certificateHash)
        var rule: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(UpdateInstaller.requirement as CFString, [], &rule), errSecSuccess)
    }

    func testDownloadsOnlyFromEavesReleases() {
        XCTAssertEqual(UpdateInstaller.downloadURL(for: "0.6.0")?.absoluteString,
                       "https://github.com/mutiyim/Eave/releases/download/v0.6.0/Eave-0.6.0.dmg")
        for bad in ["", "v0.6.0", "../0.6.0", "0.6.0/../../x", "0.6.0?x"] { XCTAssertNil(UpdateInstaller.downloadURL(for: bad), bad) }
    }

    func testRefusesAppsOfOthers() throws {
        // Apple's own signature is valid, but it isn't Eave's.
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        XCTAssertFalse(UpdateInstaller.isSigned(calculator))
        XCTAssertThrowsError(try UpdateInstaller.verify(calculator, version: "1")) { XCTAssertEqual($0 as? UpdateError, .signature) }

        let unsigned = folder.appendingPathComponent("Eave.app")
        try FileManager.default.createDirectory(at: unsigned.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try UpdateInstaller.verify(unsigned, version: "1")) { XCTAssertEqual($0 as? UpdateError, .signature) }
        XCTAssertFalse(UpdateInstaller.isReplaceable(unsigned))

        let link = folder.appendingPathComponent("Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: calculator)
        XCTAssertThrowsError(try UpdateInstaller.verify(link, version: "1")) { XCTAssertEqual($0 as? UpdateError, .notAnApp) }
    }

    func testSwapsTwoApps() throws {
        let first = folder.appendingPathComponent("a"), second = folder.appendingPathComponent("b")
        for url in [first, second] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(url.lastPathComponent.utf8).write(to: url.appendingPathComponent("name"))
        }
        try UpdateInstaller.swap(first, second)
        XCTAssertEqual(try String(contentsOf: second.appendingPathComponent("name"), encoding: .utf8), "a")
        XCTAssertEqual(try String(contentsOf: first.appendingPathComponent("name"), encoding: .utf8), "b")
        XCTAssertThrowsError(try UpdateInstaller.swap(first, folder.appendingPathComponent("missing")))
    }

    func testNeedsASystemThatCanRunIt() {
        let system = OperatingSystemVersion(majorVersion: 15, minorVersion: 1, patchVersion: 0)
        XCTAssertTrue(UpdateInstaller.runs(minimumSystem: "14.2", on: system))
        XCTAssertTrue(UpdateInstaller.runs(minimumSystem: "15.1", on: system))
        XCTAssertFalse(UpdateInstaller.runs(minimumSystem: "15.2", on: system))
        XCTAssertFalse(UpdateInstaller.runs(minimumSystem: nil, on: system))
    }
}

final class StopwatchTests: XCTestCase {
    func testPausesAndGoesOn() {
        let stopwatch = Stopwatch()
        let start = Date()
        stopwatch.start(at: start)
        XCTAssertEqual(stopwatch.elapsed(at: start + 65), 65, accuracy: 0.001)
        stopwatch.pause(at: start + 70)
        XCTAssertEqual(stopwatch.elapsed, 70)
        XCTAssertEqual(stopwatch.elapsed(at: start + 500), 70, accuracy: 0.001)
        stopwatch.start(at: start + 100)
        XCTAssertEqual(stopwatch.elapsed(at: start + 105), 75, accuracy: 0.001)
        stopwatch.reset()
        XCTAssertFalse(stopwatch.isActive || stopwatch.isRunning)
        XCTAssertEqual(stopwatch.elapsed, 0)
    }
}

final class KeepAwakeTests: XCTestCase {
    func testStopsOnALowBatteryOnly() {
        let awake = KeepAwake()
        var ended: [Bool] = []
        awake.onEnd = { ended.append($0) }
        awake.start(.hour)
        XCTAssertEqual(awake.endDate?.timeIntervalSinceNow ?? 0, 3600, accuracy: 5)
        awake.batteryChanged(level: 5, isPluggedIn: true)
        awake.batteryChanged(level: 40, isPluggedIn: false)
        XCTAssertTrue(awake.isOn)
        awake.batteryChanged(level: 10, isPluggedIn: false)
        XCTAssertFalse(awake.isOn)
        XCTAssertEqual(ended, [true])
        awake.start(.endless)
        XCTAssertNil(awake.endDate)
        awake.stop()
        XCTAssertEqual(ended, [true], "switching it off yourself is no news")
    }
}
