import XCTest
@testable import Eave

final class TrackChangeDetectorTests: XCTestCase {
    private func song(_ title: String, app: PlayerApp = .music, playing: Bool = true) -> NowPlaying {
        NowPlaying(app: app, title: title, artist: "Artist", album: "Album", isPlaying: playing,
                   duration: 200, position: 0, positionDate: Date(), artworkURL: nil)
    }

    func testFirstSongDoesNotFire() {
        var d = TrackChangeDetector()
        XCTAssertFalse(d.observe(song("A")))
    }

    func testNewSongFires() {
        var d = TrackChangeDetector()
        _ = d.observe(song("A"))
        XCTAssertTrue(d.observe(song("B")))
    }

    func testPauseResumeSameSong() {
        var d = TrackChangeDetector()
        _ = d.observe(song("A"))
        XCTAssertFalse(d.observe(song("A", playing: false)))
        XCTAssertFalse(d.observe(song("A")))
    }

    func testSkipWhilePausedFiresOnPlay() {
        var d = TrackChangeDetector()
        _ = d.observe(song("A"))
        XCTAssertFalse(d.observe(song("B", playing: false)))
        XCTAssertTrue(d.observe(song("B")))
    }

    func testNilKeepsKey() {
        var d = TrackChangeDetector()
        _ = d.observe(song("A"))
        XCTAssertFalse(d.observe(nil))
        XCTAssertFalse(d.observe(song("A")))
        XCTAssertTrue(d.observe(song("B")))
    }

    func testPlayerSwitchFires() {
        var d = TrackChangeDetector()
        _ = d.observe(song("A", app: .music))
        XCTAssertTrue(d.observe(song("A", app: .spotify)))
    }

    func testRapidSkips() {
        var d = TrackChangeDetector()
        XCTAssertFalse(d.observe(song("A")))
        XCTAssertTrue(d.observe(song("B")))
        XCTAssertTrue(d.observe(song("C")))
        XCTAssertEqual(d.lastPlayedTrackKey, song("C").trackKey)
    }
}
