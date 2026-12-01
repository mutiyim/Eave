import XCTest
@testable import Eave

final class PlayerAppTests: XCTestCase {
    func testPlayerDisplayNames() {
        XCTAssertEqual(PlayerApp.spotify.displayName, "Spotify")
        XCTAssertEqual(PlayerApp.music.displayName, "Apple Music")
    }
}
