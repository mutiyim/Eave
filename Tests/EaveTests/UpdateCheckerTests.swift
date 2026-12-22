import XCTest
@testable import Eave

/// The network is always a closure here.
@MainActor
final class UpdateCheckerTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var requests: [URLRequest] = []

    override func setUp() async throws {
        suite = "EaveUpdateTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        requests = []
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func release(_ tag: String, _ page: String = "https://github.com/mutiyim/Eave/releases/tag/v1") -> Data {
        Data(#"{"tag_name": "\#(tag)", "html_url": "\#(page)"}"#.utf8)
    }

    private func checker(version: String? = "0.2.0", status: Int = 200, body: Data? = nil) -> UpdateChecker {
        let data = body ?? release("v0.3.0")
        return UpdateChecker(defaults: defaults, currentVersion: version) { request in
            self.requests.append(request)
            return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testComparesVersionsAsNumbers() {
        XCTAssertTrue(UpdateChecker.isNewer("0.10.0", than: "0.9.0"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.0", than: "0.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer("0.2.1", than: "0.2"))
        XCTAssertFalse(UpdateChecker.isNewer("0.2", than: "0.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.1.9", than: "0.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0.0-beta", than: "0.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1..0", than: "0.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "dev"))
    }

    func testReadsARelease() {
        XCTAssertEqual(UpdateChecker.parseRelease(release("v0.3.0")),
                       AppUpdate(version: "0.3.0", url: URL(string: "https://github.com/mutiyim/Eave/releases/tag/v1")!))
        XCTAssertNil(UpdateChecker.parseRelease(Data("not json".utf8)))
        XCTAssertNil(UpdateChecker.parseRelease(Data(#"{"message": "Not Found"}"#.utf8)))
        XCTAssertNil(UpdateChecker.parseRelease(release("nightly")))
    }

    func testOpensOnlyItsOwnRepository() {
        let good = "https://github.com/mutiyim/Eave/releases/tag/v0.3.0"
        XCTAssertEqual(UpdateChecker.releasePage(for: good).absoluteString, good)
        for bad in [nil, "", "http://github.com/mutiyim/Eave/releases", "https://github.com/someone/Eave/releases",
                    "https://github.com/mutiyim/EaveEvil/releases", "https://github.com.evil.example/mutiyim/Eave/",
                    "https://evil.example/https://github.com/mutiyim/Eave/", "file:///Applications",
                    "https://github.com/mutiyim/Eave/../../evil/repo",
                    "https://github.com/mutiyim/Eave/%2e%2e/%2e%2e/evil",
                    #"https://github.com/mutiyim/Eave/..\..\evil"#] {
            XCTAssertEqual(UpdateChecker.releasePage(for: bad), UpdateChecker.releasesPage, bad ?? "nil")
        }
    }

    func testDueOnceADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateChecker.isDue(last: nil, now: now))
        XCTAssertFalse(UpdateChecker.isDue(last: now.addingTimeInterval(-86_399), now: now))
        XCTAssertTrue(UpdateChecker.isDue(last: now.addingTimeInterval(-86_400), now: now))
        XCTAssertTrue(UpdateChecker.isDue(last: now.addingTimeInterval(60), now: now))
    }

    func testTheAutomaticCheckAsksOnceADayEvenAfterARestart() async {
        let first = checker()
        first.startAutomaticChecks { true }
        for _ in 0..<100 where first.available == nil { await Task.yield() }
        let second = checker()
        second.startAutomaticChecks { true }
        let now = Date()
        XCTAssertNil(second.checkIfDue(now: now.addingTimeInterval(3600)))
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(second.available?.version, "0.3.0")
        await second.checkIfDue(now: now.addingTimeInterval(90_000))?.value
        XCTAssertEqual(requests.count, 2)
        XCTAssertNil(second.status, "automatic checks say nothing")
    }

    func testNoAutomaticCheckWhenSwitchedOffOrWithoutAVersion() {
        let off = checker()
        off.startAutomaticChecks { false }
        XCTAssertNil(off.checkIfDue())
        let bare = checker(version: nil)
        bare.startAutomaticChecks { true }
        XCTAssertNil(bare.checkIfDue())
        XCTAssertNil(checker().checkIfDue(), "not started, as in --snapshot")
        XCTAssertTrue(requests.isEmpty)
    }

    func testSendsNothingButTheName() async {
        await checker().check()
        XCTAssertEqual(requests.first?.url, UpdateChecker.latestRelease)
        XCTAssertEqual(requests.first?.allHTTPHeaderFields, ["User-Agent": "Eave", "Accept-Language": "en"])
        XCTAssertNil(requests.first?.httpBody)
    }

    func testAnswersAManualCheck() async {
        let newer = checker()
        await newer.check()
        XCTAssertEqual(newer.status, "Version 0.3.0 is available")

        let current = checker(version: "0.3.0")
        await current.check()
        XCTAssertEqual(current.status, "Eave is up to date.")
        XCTAssertNil(current.available)
        XCTAssertNil(checker().available, "forgotten once up to date")

        let failed = checker(status: 404)
        await failed.check()
        XCTAssertEqual(failed.status, "Couldn't check for updates.")
        XCTAssertFalse(failed.isChecking)
    }
}
