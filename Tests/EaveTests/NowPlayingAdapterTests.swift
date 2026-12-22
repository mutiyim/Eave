import XCTest
@testable import Eave

final class NowPlayingAdapterTests: XCTestCase {
    private func line(_ payload: [String: Any], diff: Bool = false) -> Data {
        try! JSONSerialization.data(withJSONObject: ["type": "data", "diff": diff, "payload": payload])
    }

    private func state(_ extra: [String: Any] = [:]) -> NowPlaying? {
        var payload: [String: Any] = ["title": "T", "bundleIdentifier": "com.example.player", "playing": true,
                                      "durationMicros": 100_000_000, "elapsedTimeMicros": 10_000_000,
                                      "timestampEpochMicros": 1_000_000_000_000_000]
        payload.merge(extra) { _, new in new }
        var adapter = AdapterState()
        XCTAssertTrue(adapter.apply(line: line(payload)))
        return adapter.nowPlaying()
    }

    func testDiffMerging() {
        var adapter = AdapterState()
        XCTAssertTrue(adapter.apply(line: line(["title": "A", "artist": "X", "playing": true])))
        XCTAssertTrue(adapter.apply(line: line(["playing": false, "artist": NSNull()], diff: true)))
        XCTAssertEqual(adapter.nowPlaying()?.title, "A")
        XCTAssertEqual(adapter.nowPlaying()?.artist, "")
        XCTAssertEqual(adapter.nowPlaying()?.isPlaying, false)

        XCTAssertNil(adapter.artworkData)
        XCTAssertTrue(adapter.apply(line: line(["artworkData": Data([1, 2, 3]).base64EncodedString()], diff: true)))
        XCTAssertEqual(adapter.artworkData, Data([1, 2, 3]))

        // A full state replaces everything, artwork included.
        XCTAssertTrue(adapter.apply(line: line(["title": "B"])))
        XCTAssertNil(adapter.artworkData)
        XCTAssertNil(adapter.values["playing"])
        XCTAssertTrue(adapter.apply(line: line([:])))
        XCTAssertNil(adapter.nowPlaying())

        XCTAssertFalse(adapter.apply(line: Data("not json".utf8)))
    }

    func testSplitChunks() {
        let big = String(repeating: "a", count: 300_000)
        let input = Data("one\ntwo\n\(big)\nrest".utf8)
        for size in [1, 3, 4096, 65_536, input.count] {
            var buffer = LineBuffer()
            var lines: [Data] = []
            var start = 0
            while start < input.count {
                let end = min(start + size, input.count)
                lines += buffer.append(input.subdata(in: start..<end))
                start = end
            }
            XCTAssertEqual(lines.map { String(decoding: $0, as: UTF8.self) }, ["one", "two", big], "chunk size \(size)")
        }
    }

    func testPosition() {
        let anchor = Date(timeIntervalSince1970: 1_000_000_000)
        XCTAssertEqual(state()!.currentPosition(at: anchor + 5), 15, accuracy: 0.001)
        XCTAssertEqual(state(["playbackRate": 2])!.currentPosition(at: anchor + 5), 20, accuracy: 0.001)
        XCTAssertEqual(state(["playing": false])!.currentPosition(at: anchor + 5), 10, accuracy: 0.001)
        XCTAssertEqual(state()!.currentPosition(at: anchor + 500), 100, accuracy: 0.001)
        // A live stream has no duration to cap at.
        XCTAssertEqual(state(["durationMicros": 0])!.currentPosition(at: anchor + 500), 510, accuracy: 0.001)
    }

    func testPauseReportedBeforeItsPositionKeepsTheBar() {
        let anchor = Date(timeIntervalSince1970: 1_000_000_000)
        let playing = state()!
        let stalePause = state(["playing": false])!
        let held = stalePause.holdingPosition(after: playing, at: anchor + 30)
        XCTAssertEqual(held.position, 40, accuracy: 0.001)
        XCTAssertEqual(stalePause.holdingPosition(after: held, at: anchor + 60).position, 40, accuracy: 0.001)
        // A newer report (a seek while paused) wins.
        let seeked = state(["playing": false, "elapsedTimeMicros": 70_000_000,
                            "timestampEpochMicros": 1_000_000_100_000_000])!
        XCTAssertEqual(seeked.holdingPosition(after: held, at: anchor + 101).position, 70, accuracy: 0.001)
    }

    func testParentBundleID() {
        let helper = state(["bundleIdentifier": "com.apple.WebKit.GPU",
                            "parentApplicationBundleIdentifier": "com.apple.Safari"])
        XCTAssertEqual(helper?.app.bundleID, "com.apple.Safari")
        XCTAssertEqual(state()?.app.bundleID, "com.example.player")
        XCTAssertEqual(state()?.app.displayName, "com.example.player") // not installed
        XCTAssertEqual(state(["bundleIdentifier": "com.apple.Music"])?.app.displayName, "Apple Music")
    }

    func testUnsupportedControls() {
        let unknown = state()!
        XCTAssertTrue(unknown.canPlayPause && unknown.canSkipNext && unknown.canSkipPrevious && unknown.canSeek)

        let limited = state(["supportedCommands": [["id": 2, "enabled": true], ["id": 4, "enabled": false]]])!
        XCTAssertTrue(limited.canPlayPause)
        XCTAssertFalse(limited.canSkipNext)     // listed but disabled
        XCTAssertFalse(limited.canSkipPrevious) // not listed

        let prohibited = state(["prohibitsSkip": true])!
        XCTAssertFalse(prohibited.canSkipNext || prohibited.canSkipPrevious)
        XCTAssertFalse(state(["durationMicros": 0])!.canSeek)
    }

    /// Privacy: titles from other apps never reach Apple's search. `find`
    /// returns before any request.
    func testArtworkSearchOnlyForMusicAndSpotify() async {
        XCTAssertTrue(ArtworkSearch.mayLookUp(.music))
        XCTAssertTrue(ArtworkSearch.mayLookUp(.spotify))
        for bundleID in ["com.apple.Safari", "com.google.Chrome", "org.videolan.vlc", ""] {
            XCTAssertFalse(ArtworkSearch.mayLookUp(PlayerApp(bundleID: bundleID)))
        }
        let video = state(["bundleIdentifier": "com.google.Chrome", "artist": "Channel", "title": "A video"])!
        let (image, source) = await ArtworkSearch.find(for: video)
        XCTAssertNil(image)
        XCTAssertEqual(source, "search skipped: not Music or Spotify")
    }

    func testLateMetadataAndFlappingTitlesDoNotRepeatTheBanner() {
        func track(_ title: String, artist: String = "X") -> NowPlaying { state(["title": title, "artist": artist])! }
        let start = Date()
        var detector = TrackChangeDetector()
        XCTAssertFalse(detector.observe(track("A"), at: start))
        XCTAssertTrue(detector.observe(track("B", artist: ""), at: start + 1))
        XCTAssertFalse(detector.observe(track("B"), at: start + 1.5)) // artist filled in
        XCTAssertFalse(detector.observe(nil, at: start + 2))
        XCTAssertFalse(detector.observe(track("B"), at: start + 3))
        XCTAssertTrue(detector.observe(track("A"), at: start + 4))
        XCTAssertFalse(detector.observe(track("B"), at: start + 5)) // flapping
        XCTAssertFalse(detector.observe(track("A"), at: start + 6))
        XCTAssertTrue(detector.observe(track("B"), at: start + 20))
    }

    @MainActor
    func testFailingStreamGivesUpAfterTheRetries() async {
        let missing = URL(fileURLWithPath: "/nonexistent")
        let stream = MediaRemoteStream(script: missing, framework: missing, retryDelays: [0.05, 0.05])
        let gaveUp = expectation(description: "gave up")
        stream.onFailure = { gaveUp.fulfill() }
        stream.start()
        await fulfillment(of: [gaveUp], timeout: 10)
    }

    /// Runs the real adapter from a built app, without sending any command:
    /// `EAVE_APP=$PWD/build/Eave.app swift test --filter Bundled`
    @MainActor
    func testBundledStreamStartsAndStops() async throws {
        guard let app = ProcessInfo.processInfo.environment["EAVE_APP"] else { throw XCTSkip("EAVE_APP not set") }
        let contents = URL(fileURLWithPath: app).appendingPathComponent("Contents")
        let stream = MediaRemoteStream(
            script: contents.appendingPathComponent("Resources/mediaremote-adapter.pl"),
            framework: contents.appendingPathComponent("Frameworks/MediaRemoteAdapter.framework"))
        let received = expectation(description: "first state")
        received.assertForOverFulfill = false
        stream.onChange = { _, _ in received.fulfill() }
        stream.start()
        let child = try XCTUnwrap(stream.process)
        await fulfillment(of: [received], timeout: 10)
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "rss=,%cpu=,time=", "-p", String(child.processIdentifier)]
        try await Task.sleep(nanoseconds: 3_000_000_000)
        try ps.run() // prints KB, %CPU and CPU time of the perl child
        ps.waitUntilExit()
        stream.stop()
        child.waitUntilExit()
        XCTAssertFalse(child.isRunning)
    }
}
