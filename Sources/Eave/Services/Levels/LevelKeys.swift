import CoreGraphics

/// Decisions behind the volume and brightness keys. No side effects, so all of
/// it can be tested without touching the keyboard, the sound or the display.

enum LevelKind: String {
    case volume, brightness
}

/// What the island shows after a key press.
struct LevelReading: Equatable {
    let kind: LevelKind
    /// 0...1
    let value: Double
    var isMuted = false

    var percent: Int { Int((value * 100).rounded()) }

    var symbol: String {
        switch kind {
        case .brightness:
            return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if isMuted { return "speaker.slash.fill" }
            if value <= 0 { return "speaker.fill" }
            return "speaker.wave.\(value < 1.0 / 3 ? 1 : value < 2.0 / 3 ? 2 : 3).fill"
        }
    }
}

/// The keys Eave can take over. Raw values are the NX_KEYTYPE codes in ev_keymap.h.
enum LevelKey: Int {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7

    var kind: LevelKind {
        switch self {
        case .volumeUp, .volumeDown, .mute: return .volume
        case .brightnessUp, .brightnessDown: return .brightness
        }
    }
}

struct LevelKeyEvent: Equatable {
    let key: LevelKey
    let isDown: Bool
    let isRepeat: Bool
}

extension LevelKeyEvent {
    /// Decodes a system-defined event; nil for everything that is not one of our keys.
    init?(subtype: Int, data1: Int) {
        guard subtype == 8, let key = LevelKey(rawValue: (data1 >> 16) & 0xFFFF) else { return nil }
        switch (data1 >> 8) & 0xFF {
        case 0x0A: self.init(key: key, isDown: true, isRepeat: data1 & 1 != 0)
        case 0x0B: self.init(key: key, isDown: false, isRepeat: false)
        default: return nil
        }
    }
}

/// The modifier combinations Eave handles. Any other one belongs to macOS
/// (Option opens a Settings pane, Command and Control act on displays).
enum LevelKeyModifiers {
    case none, shift, shiftOption

    init?(_ flags: CGEventFlags) {
        switch flags.intersection([.maskShift, .maskAlternate, .maskControl, .maskCommand]) {
        case []: self = .none
        case .maskShift: self = .shift
        case [.maskShift, .maskAlternate]: self = .shiftOption
        default: return nil
        }
    }

    /// Quarter steps.
    var isFine: Bool { self == .shiftOption }

    /// Shift alone inverts the system's "play feedback when volume is changed".
    func playsFeedback(systemSetting: Bool) -> Bool { systemSetting != (self == .shift) }
}

enum LevelStep {
    /// The next of 16 (fine: 64) steps, counted from the nearest one: a device that
    /// rounds the volume it is given would otherwise never leave its step.
    static func next(from value: Double, up: Bool, fine: Bool) -> Double {
        let steps: Double = fine ? 64 : 16
        let nearest = (min(max(value, 0), 1) * steps).rounded()
        return min(max(nearest + (up ? 1 : -1), 0), steps) / steps
    }
}

/// What Eave can change right now.
struct LevelAccess: Equatable {
    var volume = false
    var mute = false
    var brightness = false

    func allows(_ key: LevelKey) -> Bool {
        switch key {
        case .volumeUp, .volumeDown: return volume
        case .mute: return mute
        case .brightnessUp, .brightnessDown: return brightness
        }
    }
}

/// Whether this login session is in front and unlocked. Unknown counts as yes.
struct LevelSession: Equatable {
    var isLocked = false
    var isActive = true

    var allowsKeys: Bool { isActive && !isLocked }
}

extension LevelSession {
    /// From `CGSessionCopyCurrentDictionary()`.
    init(dictionary: [String: Any]?) {
        self.init(isLocked: dictionary?["CGSSessionScreenIsLocked"] as? Bool ?? false,
                  isActive: dictionary?[kCGSessionOnConsoleKey] as? Bool ?? true)
    }
}

/// Remembers which presses Eave took, so repeats and the key up go the same way as the key down.
struct LevelKeyPresses {
    private var taken: Set<LevelKey> = []

    /// - Parameter canPerform: Eave can carry out this key itself, right now.
    mutating func handle(_ event: LevelKeyEvent, canPerform: Bool) -> (swallow: Bool, perform: Bool) {
        guard event.isDown else { return (taken.remove(event.key) != nil, false) }
        if event.isRepeat {
            let swallow = taken.contains(event.key)
            return (swallow, swallow && canPerform && event.key != .mute)
        }
        if canPerform { taken.insert(event.key) } else { taken.remove(event.key) }
        return (canPerform, canPerform)
    }

    mutating func reset() { taken.removeAll() }
}
