import CoreGraphics
import Foundation

/// Which display the island appears on.
enum DisplayMode: String, CaseIterable {
    case main, active
}

/// What opens the collapsed island.
enum OpenMode: String, CaseIterable {
    case hover, click
}

/// User preferences, persisted in UserDefaults. Pass `nil` for an in-memory
/// store that writes nothing (used by `--snapshot`).
final class SettingsStore: ObservableObject {
    static let widthRange: ClosedRange<CGFloat> = 40...120
    static let defaultSideWidth: CGFloat = 64
    static let openingDelayRange: ClosedRange<TimeInterval> = 0...1
    static let defaultOpeningDelay: TimeInterval = 0.3

    private static let widthKey = "settings.compactSideWidth"
    private static let displayModeKey = "settings.displayMode"
    private static let hideInFullScreenKey = "settings.hideInFullScreen"
    private static let showLevelsKey = "settings.showLevels"
    private static let openModeKey = "settings.openMode"
    private static let openingDelayKey = "settings.openingDelay"
    private static let swipeGesturesKey = "settings.swipeGestures"

    private static let fileShelfKey = "settings.fileShelf"
    private static let keyboardShortcutKey = "settings.keyboardShortcut"
    private static let customTimerKey = "settings.customTimerMinutes"
    private static let mutedAppsKey = "settings.mutedApps"
    private static let screenshotsToShelfKey = "settings.screenshotsToShelf"
    private static let showDownloadsKey = "settings.showDownloads"
    private static let showHeadphonesKey = "settings.showHeadphones"
    private static let microphoneShortcutKey = "settings.microphoneShortcut"
    private static let showCapsLockKey = "settings.showCapsLock"
    private static let showRemindersKey = "settings.showReminders"
    private static let installUpdatesKey = "settings.installUpdates"
    private static let checkForUpdatesKey = "settings.checkForUpdates"

    private let defaults: UserDefaults?

    /// Main display, or whichever display the pointer is on.
    @Published var displayMode: DisplayMode {
        didSet { defaults?.set(displayMode.rawValue, forKey: Self.displayModeKey) }
    }

    /// Hide the island while the display shows a full-screen app.
    @Published var hideInFullScreen: Bool {
        didSet { defaults?.set(hideInFullScreen, forKey: Self.hideInFullScreenKey) }
    }

    /// Take over the volume and brightness keys and show the level in the island.
    @Published var showLevels: Bool {
        didSet { defaults?.set(showLevels, forKey: Self.showLevelsKey) }
    }

    /// Open the island by resting the pointer on it, or only by clicking it.
    @Published var openMode: OpenMode {
        didSet { defaults?.set(openMode.rawValue, forKey: Self.openModeKey) }
    }

    /// Seconds the pointer rests on the island before it opens (hover mode).
    @Published var openingDelay: TimeInterval {
        didSet {
            let clamped = Self.clamp(openingDelay)
            defaults?.set(clamped, forKey: Self.openingDelayKey)
            if clamped != openingDelay { openingDelay = clamped }
        }
    }

    /// Two-finger trackpad swipes on the island.
    @Published var swipeGestures: Bool {
        didSet { defaults?.set(swipeGestures, forKey: Self.swipeGesturesKey) }
    }

    /// The Shelf tab and opening the island when a file is dragged to it.
    @Published var fileShelf: Bool {
        didSet { defaults?.set(fileShelf, forKey: Self.fileShelfKey) }
    }

    /// ⌃⌥⌘E opens and closes the island.
    @Published var keyboardShortcut: Bool {
        didSet { defaults?.set(keyboardShortcut, forKey: Self.keyboardShortcutKey) }
    }

    /// The length last chosen in the Timer tab.
    @Published var customTimerMinutes: Int {
        didSet { defaults?.set(customTimerMinutes, forKey: Self.customTimerKey) }
    }

    /// Apps whose notifications stay out of the island: bundle id to name.
    @Published var mutedApps: [String: String] {
        didSet { defaults?.set(mutedApps, forKey: Self.mutedAppsKey) }
    }

    /// Put new screenshots on the shelf. Off at first: macOS asks for the folder.
    @Published var screenshotsToShelf: Bool {
        didSet { defaults?.set(screenshotsToShelf, forKey: Self.screenshotsToShelfKey) }
    }

    /// Name finished downloads in the island. Off at first: macOS asks for the folder.
    @Published var showDownloads: Bool {
        didSet { defaults?.set(showDownloads, forKey: Self.showDownloadsKey) }
    }

    /// Name headphones in the island when they connect and when their charge gets low.
    @Published var showHeadphones: Bool {
        didSet { defaults?.set(showHeadphones, forKey: Self.showHeadphonesKey) }
    }

    /// ⌃⌥⌘M turns the microphone off and on.
    @Published var microphoneShortcut: Bool {
        didSet { defaults?.set(microphoneShortcut, forKey: Self.microphoneShortcutKey) }
    }

    /// Show briefly when Caps Lock goes on or off.
    @Published var showCapsLock: Bool {
        didSet { defaults?.set(showCapsLock, forKey: Self.showCapsLockKey) }
    }

    /// Today's reminders in the Calendar tab. Off at first: macOS asks for access.
    @Published var showReminders: Bool {
        didSet { defaults?.set(showReminders, forKey: Self.showRemindersKey) }
    }

    /// Install newer versions without asking.
    @Published var installUpdates: Bool {
        didSet { defaults?.set(installUpdates, forKey: Self.installUpdatesKey) }
    }

    /// Ask GitHub once a day whether a newer version is out.
    @Published var checkForUpdates: Bool {
        didSet { defaults?.set(checkForUpdates, forKey: Self.checkForUpdatesKey) }
    }

    /// Width of each side of the compact island, clamped into `widthRange`.
    @Published var compactSideWidth: CGFloat {
        didSet {
            let clamped = min(max(compactSideWidth, Self.widthRange.lowerBound), Self.widthRange.upperBound)
            // Persist the clamped value; the reassignment below doesn't re-run didSet.
            defaults?.set(Double(clamped), forKey: Self.widthKey)
            if clamped != compactSideWidth { compactSideWidth = clamped }
        }
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        displayMode = (defaults?.string(forKey: Self.displayModeKey)).flatMap(DisplayMode.init(rawValue:)) ?? .main
        hideInFullScreen = defaults?.object(forKey: Self.hideInFullScreenKey) as? Bool ?? true
        showLevels = defaults?.object(forKey: Self.showLevelsKey) as? Bool ?? true
        openMode = (defaults?.string(forKey: Self.openModeKey)).flatMap(OpenMode.init(rawValue:)) ?? .hover
        openingDelay = Self.clamp(defaults?.object(forKey: Self.openingDelayKey) as? Double ?? Self.defaultOpeningDelay)
        swipeGestures = defaults?.object(forKey: Self.swipeGesturesKey) as? Bool ?? true
        fileShelf = defaults?.object(forKey: Self.fileShelfKey) as? Bool ?? true
        keyboardShortcut = defaults?.object(forKey: Self.keyboardShortcutKey) as? Bool ?? true
        customTimerMinutes = TimerLength.clamp(defaults?.object(forKey: Self.customTimerKey) as? Int ?? TimerLength.initial)
        mutedApps = defaults?.dictionary(forKey: Self.mutedAppsKey) as? [String: String] ?? [:]
        screenshotsToShelf = defaults?.object(forKey: Self.screenshotsToShelfKey) as? Bool ?? false
        showDownloads = defaults?.object(forKey: Self.showDownloadsKey) as? Bool ?? false
        showHeadphones = defaults?.object(forKey: Self.showHeadphonesKey) as? Bool ?? true
        microphoneShortcut = defaults?.object(forKey: Self.microphoneShortcutKey) as? Bool ?? true
        showCapsLock = defaults?.object(forKey: Self.showCapsLockKey) as? Bool ?? true
        showReminders = defaults?.object(forKey: Self.showRemindersKey) as? Bool ?? false
        installUpdates = defaults?.object(forKey: Self.installUpdatesKey) as? Bool ?? true
        checkForUpdates = defaults?.object(forKey: Self.checkForUpdatesKey) as? Bool ?? true
        if let stored = defaults?.object(forKey: Self.widthKey) as? Double {
            compactSideWidth = min(max(CGFloat(stored), Self.widthRange.lowerBound), Self.widthRange.upperBound)
        } else {
            compactSideWidth = Self.defaultSideWidth
        }
    }
    private static func clamp(_ delay: TimeInterval) -> TimeInterval {
        min(max(delay, openingDelayRange.lowerBound), openingDelayRange.upperBound)
    }
}
