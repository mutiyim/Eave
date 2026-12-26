import AppKit

/// How the island is opened and what a two-finger swipe does. Everything here is
/// decisions only (except the last function, which reads a view tree), so it can
/// be tested without touching the pointer.

/// Decides when resting the pointer on the island opens it.
struct IslandOpening {
    /// Set when a swipe closed the island or skipped a track: hovering must not open it right away.
    private(set) var isHeldShut = false
    /// Opened from the keyboard, so the pointer being elsewhere must not close it.
    private(set) var isPinned = false

    /// The delay after which to open the collapsed island; nil to not open it.
    mutating func pointerMoved(inside: Bool, mode: OpenMode, delay: TimeInterval) -> TimeInterval? {
        guard inside else {
            isHeldShut = false
            return nil
        }
        return mode == .hover && !isHeldShut ? delay : nil
    }

    mutating func holdShut() { isHeldShut = true }
    mutating func opened(byKeyboard: Bool = false) {
        isHeldShut = false
        isPinned = byKeyboard
    }
    mutating func closed() { isPinned = false }

    /// Whether the open island stays open with the pointer here. Once the pointer
    /// has been on a pinned island, leaving closes it as usual.
    mutating func staysOpen(inside: Bool) -> Bool {
        if inside { isPinned = false }
        return inside || isPinned
    }
}

/// Tells a file drag from the other things that move the pointer with a button
/// down. The drag pasteboard keeps its last contents, so only a change made
/// since the button went down counts.
struct FileDrag {
    private var baseline: Int

    init(changeCount: Int) { baseline = changeCount }

    /// The button went down or up.
    mutating func reset(changeCount: Int) { baseline = changeCount }

    func isUnderWay(changeCount: Int, hasFiles: () -> Bool) -> Bool {
        changeCount != baseline && hasFiles()
    }
}

/// Where the fingers move on the trackpad.
enum SwipeDirection {
    case left, right, up, down
}

/// One scroll event, reduced to what the recognizer needs.
struct SwipeInput {
    /// `none` is a mouse wheel (no phases) or fingers merely resting.
    enum Phase { case began, changed, ended, none }

    var phase: Phase
    var deltaX: CGFloat = 0
    var deltaY: CGFloat = 0
    var isMomentum = false
    /// True with natural scrolling, where the deltas already follow the fingers.
    var isInverted = true
}

extension SwipeInput {
    init(_ event: NSEvent) {
        let phase: Phase
        if event.phase.contains(.began) {
            phase = .began
        } else if !event.phase.isDisjoint(with: [.changed, .stationary]) {
            phase = .changed
        } else if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            phase = .ended
        } else {
            phase = .none
        }
        self.init(phase: phase, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                  isMomentum: !event.momentumPhase.isEmpty, isInverted: event.isDirectionInvertedFromDevice)
    }
}

/// Turns the scroll events of one two-finger gesture into at most one swipe.
struct SwipeRecognizer {
    /// Movement after which the gesture is horizontal or vertical for good.
    static let lockDistance: CGFloat = 8
    /// Movement along that axis that makes a swipe.
    static let threshold: CGFloat = 40

    /// The swipe under way and how far it is towards the threshold (0..<1).
    private(set) var pull: (direction: SwipeDirection, progress: CGFloat)?

    private var isTracking = false
    private var isHorizontal: Bool?
    /// Finger movement so far: x to the right, y downwards.
    private var x: CGFloat = 0
    private var y: CGFloat = 0

    mutating func handle(_ input: SwipeInput) -> SwipeDirection? {
        guard !input.isMomentum else { return nil }
        switch input.phase {
        case .none:
            return nil
        case .ended:
            reset()
            return nil
        case .began:
            reset()
            isTracking = true
        case .changed:
            guard isTracking else { return nil }
        }

        let sign: CGFloat = input.isInverted ? 1 : -1
        x += sign * input.deltaX
        y += sign * input.deltaY
        if isHorizontal == nil, max(abs(x), abs(y)) >= Self.lockDistance {
            isHorizontal = abs(x) > abs(y)
        }
        guard let isHorizontal else { return nil }

        let distance = isHorizontal ? x : y
        let direction: SwipeDirection = isHorizontal ? (distance < 0 ? .left : .right) : (distance < 0 ? .up : .down)
        guard abs(distance) >= Self.threshold else {
            pull = (direction, abs(distance) / Self.threshold)
            return nil
        }
        reset() // the rest of this gesture is ignored
        return direction
    }

    private mutating func reset() {
        isTracking = false
        isHorizontal = nil
        x = 0
        y = 0
        pull = nil
    }
}

/// What a swipe over the island does.
enum SwipeAction: Equatable {
    case nextTrack, previousTrack, open, close
    case show(NotchViewModel.Tab)

    /// Hovering must not open the island after this until the pointer has left.
    var holdsIslandShut: Bool {
        switch self {
        case .close, .nextTrack, .previousTrack: return true
        case .open, .show: return false
        }
    }

    /// - Parameters:
    ///   - track: The song, when music is what the collapsed island shows.
    ///   - overList: The pointer is over a list that scrolls vertically.
    ///   - overRow: The pointer is over a row that scrolls sideways.
    ///   - tabs: The tabs on show, left to right.
    init?(_ direction: SwipeDirection, isExpanded: Bool, tab: NotchViewModel.Tab,
          track: NowPlaying?, overList: Bool, overRow: Bool = false,
          tabs: [NotchViewModel.Tab] = NotchViewModel.Tab.displayOrder) {
        switch (isExpanded, direction) {
        case (false, .left) where track?.canSkipNext == true: self = .nextTrack
        case (false, .right) where track?.canSkipPrevious == true: self = .previousTrack
        case (false, .down): self = .open
        case (true, .up) where !overList: self = .close
        case (true, .left) where !overRow, (true, .right) where !overRow:
            guard let index = tabs.firstIndex(of: tab) else { return nil }
            let next = index + (direction == .left ? 1 : -1)
            guard tabs.indices.contains(next) else { return nil }
            self = .show(tabs[next])
        default: return nil
        }
    }
}

extension NSView {
    /// Whether `point` (in window coordinates) is over a list with more rows than
    /// room, or with `sideways` a row with more items than room.
    func hasScrollableList(at point: NSPoint, sideways: Bool = false) -> Bool {
        if let scroll = self as? NSScrollView, let document = scroll.documentView,
           sideways ? document.frame.width > scroll.contentView.bounds.width + 1
                    : document.frame.height > scroll.contentView.bounds.height + 1,
           scroll.bounds.contains(scroll.convert(point, from: nil)) {
            return true
        }
        return subviews.contains { $0.hasScrollableList(at: point, sideways: sideways) }
    }
}
