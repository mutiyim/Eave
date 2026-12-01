import CoreGraphics
import Foundation

/// Which display the island appears on.
enum DisplayMode: String, CaseIterable {
    case main, active
}

/// User preferences, persisted in UserDefaults. Pass `nil` for an in-memory
/// store that writes nothing (used by `--snapshot`).
final class SettingsStore: ObservableObject {
    static let widthRange: ClosedRange<CGFloat> = 40...120
    static let defaultSideWidth: CGFloat = 64

    private static let widthKey = "settings.compactSideWidth"
    private static let displayModeKey = "settings.displayMode"
    private static let hideInFullScreenKey = "settings.hideInFullScreen"

    private let defaults: UserDefaults?

    /// Main display, or whichever display the pointer is on.
    @Published var displayMode: DisplayMode {
        didSet { defaults?.set(displayMode.rawValue, forKey: Self.displayModeKey) }
    }

    /// Hide the island while the display shows a full-screen app.
    @Published var hideInFullScreen: Bool {
        didSet { defaults?.set(hideInFullScreen, forKey: Self.hideInFullScreenKey) }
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
        if let stored = defaults?.object(forKey: Self.widthKey) as? Double {
            compactSideWidth = min(max(CGFloat(stored), Self.widthRange.lowerBound), Self.widthRange.upperBound)
        } else {
            compactSideWidth = Self.defaultSideWidth
        }
    }
}
