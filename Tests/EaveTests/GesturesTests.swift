import AppKit
import SwiftUI
import XCTest
@testable import Eave

final class SwipeRecognizerTests: XCTestCase {
    private var recognizer = SwipeRecognizer()

    private func send(_ phase: SwipeInput.Phase, x: CGFloat = 0, y: CGFloat = 0,
                      momentum: Bool = false, inverted: Bool = true) -> SwipeDirection? {
        recognizer.handle(SwipeInput(phase: phase, deltaX: x, deltaY: y, isMomentum: momentum, isInverted: inverted))
    }

    func testNeedsTheThreshold() {
        XCTAssertNil(send(.began, x: -20))
        XCTAssertNil(send(.changed, x: -19))
        XCTAssertEqual(recognizer.pull?.direction, .left)
        XCTAssertEqual(recognizer.pull?.progress ?? 0, 39.0 / 40, accuracy: 0.001)
        XCTAssertNil(send(.ended))
        XCTAssertNil(recognizer.pull)
    }

    func testAllDirections() {
        XCTAssertEqual(send(.began, x: -50), .left)
        XCTAssertEqual(send(.began, x: 50), .right)
        XCTAssertEqual(send(.began, y: -50), .up)
        XCTAssertEqual(send(.began, y: 50), .down)
    }

    func testAxisStaysLocked() {
        XCTAssertNil(send(.began, x: 10, y: 3))
        XCTAssertNil(send(.changed, y: 200))
        XCTAssertEqual(send(.changed, x: 30), .right)
    }

    func testOneActionPerGesture() {
        XCTAssertEqual(send(.began, x: 60), .right)
        XCTAssertNil(send(.changed, x: 60))
        XCTAssertNil(send(.changed, y: 90))
        XCTAssertNil(send(.ended))
        XCTAssertEqual(send(.began, x: 60), .right)
    }

    func testIgnoresMomentum() {
        XCTAssertNil(send(.began, x: 30))
        XCTAssertNil(send(.ended))
        XCTAssertNil(send(.changed, x: 100, momentum: true))
        XCTAssertNil(send(.began, x: 100, momentum: true))
    }

    /// Without natural scrolling the deltas run against the fingers.
    func testFollowsTheFingersWithoutNaturalScrolling() {
        XCTAssertEqual(send(.began, x: 50, inverted: false), .left)
        XCTAssertEqual(send(.began, y: -50, inverted: false), .down)
    }

    func testMouseWheelDoesNothing() {
        XCTAssertNil(send(.none, y: 500))
        XCTAssertNil(send(.none, x: 500))
        XCTAssertNil(recognizer.pull)
    }

    func testChangesWithoutABeginningAreIgnored() {
        XCTAssertNil(send(.changed, x: 500))
    }
}

final class SwipeActionTests: XCTestCase {
    private func track(next: Bool = true, previous: Bool = true) -> NowPlaying {
        var track = NowPlaying(app: .music, title: "t", artist: "a", album: "b", isPlaying: true,
                               duration: 1, position: 0, positionDate: Date(), artworkURL: nil)
        track.canSkipNext = next
        track.canSkipPrevious = previous
        return track
    }

    private func action(_ direction: SwipeDirection, expanded: Bool, tab: NotchViewModel.Tab = .home,
                        track: NowPlaying? = nil, overList: Bool = false) -> SwipeAction? {
        SwipeAction(direction, isExpanded: expanded, tab: tab, track: track, overList: overList)
    }

    func testCollapsed() {
        XCTAssertEqual(action(.left, expanded: false, track: track()), .nextTrack)
        XCTAssertEqual(action(.right, expanded: false, track: track()), .previousTrack)
        XCTAssertNil(action(.left, expanded: false, track: track(next: false)))
        XCTAssertNil(action(.right, expanded: false, track: track(previous: false)))
        XCTAssertNil(action(.left, expanded: false))
        XCTAssertEqual(action(.down, expanded: false), .open)
        XCTAssertNil(action(.up, expanded: false))
    }

    func testExpanded() {
        XCTAssertEqual(action(.left, expanded: true), .show(.shelf))
        XCTAssertEqual(action(.right, expanded: true, tab: .notifications), .show(.shelf))
        XCTAssertNil(action(.right, expanded: true, tab: .home))
        XCTAssertNil(action(.left, expanded: true, tab: .mixer))
        XCTAssertEqual(action(.up, expanded: true), .close)
        XCTAssertNil(action(.up, expanded: true, overList: true))
        XCTAssertEqual(action(.left, expanded: true, overList: true), .show(.shelf))
        XCTAssertNil(action(.down, expanded: true))
    }
}

final class IslandOpeningTests: XCTestCase {
    func testSkippingATrackOrClosingHoldsTheIslandShut() {
        XCTAssertTrue(SwipeAction.nextTrack.holdsIslandShut)
        XCTAssertTrue(SwipeAction.previousTrack.holdsIslandShut)
        XCTAssertTrue(SwipeAction.close.holdsIslandShut)
        XCTAssertFalse(SwipeAction.open.holdsIslandShut)
        XCTAssertFalse(SwipeAction.show(.home).holdsIslandShut)
    }

    func testHoverOpensAfterTheDelay() {
        var opening = IslandOpening()
        XCTAssertEqual(opening.pointerMoved(inside: true, mode: .hover, delay: 0.4), 0.4)
        XCTAssertNil(opening.pointerMoved(inside: false, mode: .hover, delay: 0.4))
    }

    func testClickModeNeverOpensOnHover() {
        var opening = IslandOpening()
        XCTAssertNil(opening.pointerMoved(inside: true, mode: .click, delay: 0))
    }

    func testStaysShutUntilThePointerLeft() {
        var opening = IslandOpening()
        opening.holdShut()
        XCTAssertNil(opening.pointerMoved(inside: true, mode: .hover, delay: 0.1))
        XCTAssertNil(opening.pointerMoved(inside: true, mode: .hover, delay: 0.1))
        XCTAssertNil(opening.pointerMoved(inside: false, mode: .hover, delay: 0.1))
        XCTAssertEqual(opening.pointerMoved(inside: true, mode: .hover, delay: 0.1), 0.1)
    }

    func testOpeningByHandReleasesTheHold() {
        var opening = IslandOpening()
        opening.holdShut()
        opening.opened()
        XCTAssertFalse(opening.isHeldShut)
    }
}

/// The lists are SwiftUI `ScrollView`s behind `ViewThatFits`; this checks they are
/// still found as AppKit scroll views. The window is never put on screen.
@MainActor
final class ScrollableListTests: XCTestCase {
    func testARowThatScrollsSidewaysKeepsItsSwipes() {
        let row = HStack { ForEach(0..<20, id: \.self) { Text("Tile \($0)").frame(width: 60) } }
        let list = ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal, showsIndicators: false) { row }
        }
        let host = hosted(list)
        XCTAssertTrue(host.hasScrollableList(at: NSPoint(x: 100, y: 50), sideways: true))
        XCTAssertFalse(host.hasScrollableList(at: NSPoint(x: 100, y: 50)))
        XCTAssertNil(SwipeAction(.left, isExpanded: true, tab: .shelf, track: nil, overList: false, overRow: true))
    }

    private func hosted(_ view: some View) -> NSView {
        let host = NSHostingView(rootView: view.frame(width: 200, height: 100))
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func isOverList(rows count: Int, at point: NSPoint) -> Bool {
        let rows = VStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { Text("Row \($0)").frame(height: 30) }
        }
        let list = ViewThatFits(in: .vertical) {
            rows.frame(maxHeight: .infinity, alignment: .top)
            ScrollView(.vertical, showsIndicators: false) { rows }
        }
        let host = hosted(list)
        return host.hasScrollableList(at: point)
    }

    func testOnlyAnOverflowingListCounts() {
        XCTAssertTrue(isOverList(rows: 20, at: NSPoint(x: 100, y: 50)))
        XCTAssertFalse(isOverList(rows: 20, at: NSPoint(x: 100, y: 150)))
        XCTAssertFalse(isOverList(rows: 2, at: NSPoint(x: 100, y: 50)))
    }
}

final class SwipeHintTests: XCTestCase {
    func testSmallAndStillWithReduceMotion() {
        XCTAssertEqual(Motion.swipeHint(.left, progress: 1, reduced: false), CGSize(width: -4, height: 0))
        XCTAssertEqual(Motion.swipeHint(.right, progress: 9, reduced: false), CGSize(width: 4, height: 0))
        XCTAssertEqual(Motion.swipeHint(.down, progress: 1, reduced: false), CGSize(width: 0, height: 4))
        XCTAssertEqual(Motion.swipeHint(.up, progress: 1, reduced: false), .zero)
        XCTAssertEqual(Motion.swipeHint(.left, progress: 1, reduced: true), .zero)
    }
}

final class LevelSessionTests: XCTestCase {
    func testUnknownCountsAsUnlocked() {
        XCTAssertTrue(LevelSession(dictionary: nil).allowsKeys)
        XCTAssertTrue(LevelSession(dictionary: [:]).allowsKeys)
    }

    func testLockedOrInactive() {
        XCTAssertFalse(LevelSession(dictionary: ["CGSSessionScreenIsLocked": true]).allowsKeys)
        XCTAssertFalse(LevelSession(dictionary: [kCGSessionOnConsoleKey: false]).allowsKeys)
        XCTAssertTrue(LevelSession(dictionary: [kCGSessionOnConsoleKey: true]).allowsKeys)
    }
}
