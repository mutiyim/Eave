import AppKit
import Combine
import SwiftUI

/// A short-lived event shown in the compact island (e.g. charger plugged in).
enum TransientEvent: Equatable {
    case charging(level: Int)
    case unplugged(level: Int)
    case lowBattery(level: Int)
    case timerFinished
}

/// What the compact (not hovered) island is currently showing, by priority.
enum CompactActivity: Equatable {
    case transient(TransientEvent)
    case notification(NotificationItem)
    /// A new song started: the island grows downward for a few seconds.
    case trackChange(NowPlaying)
    case timer
    case event(CalendarEvent)
    case media
    /// Shown while the width slider moves, so the change is visible live.
    case widthPreview

    var id: String {
        switch self {
        case .transient(let e): return "transient-\(e)"
        case .notification(let n): return "notification-\(n.id)"
        case .trackChange(let n): return "track-\(n.trackKey)"
        case .timer: return "timer"
        case .event(let e): return "event-\(e.id)"
        case .media: return "media"
        case .widthPreview: return "widthPreview"
        }
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home, notifications, mixer, calendar, timer
        var id: String { rawValue }
        /// Tabs left of the notch: just Home.
        static let leftTabs: [Tab] = [.home]
        /// Tabs right of the notch, so neither side runs under it.
        static let rightTabs: [Tab] = [.notifications, .calendar, .timer, .mixer]
        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .notifications: return "bell.fill"
            case .mixer: return "slider.horizontal.3"
            case .calendar: return "calendar"
            case .timer: return "timer"
            }
        }
    }

    // Layout constants
    static let expandedSize = CGSize(width: 560, height: 182)
    /// Width of the borderless panel hosting the island.
    static let panelWidth: CGFloat = expandedSize.width + 80
    static let collapsedTopRadius: CGFloat = 6
    static let expandedTopRadius: CGFloat = 12

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    /// True while the frontmost app is full screen on the island's display.
    @Published private(set) var isHiddenForFullScreen = false
    @Published private(set) var notchSize = CGSize(width: 185, height: 32)
    @Published private(set) var transient: TransientEvent?
    @Published private(set) var isWidthPreviewActive = false
    @Published private(set) var trackBanner: NowPlaying?

    let media = MediaService()
    let battery = BatteryService()
    let timer = TimerService()
    let calendar = CalendarService()
    let notifications = NotificationService()
    let mixer = MixerService()
    /// Not applied in `--snapshot` runs, which must not touch Login Items.
    let launchAtLogin = LaunchAtLoginService(applyDefault: !CommandLine.arguments.contains("--snapshot"))
    /// In memory for `--snapshot`, so snapshot runs never touch real preferences.
    let settings = SettingsStore(defaults: CommandLine.arguments.contains("--snapshot") ? nil : .standard)

    private var cancellables = Set<AnyCancellable>()
    private var transientWork: DispatchWorkItem?
    private var widthPreviewWork: DispatchWorkItem?
    private var trackBannerWork: DispatchWorkItem?
    private var trackDetector = TrackChangeDetector()
    private var batteryAlerts = BatteryAlertTracker()

    init() {
        // Re-render whenever any service changes.
        media.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        battery.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        timer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        calendar.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        notifications.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        mixer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        launchAtLogin.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        // Services that poll only do so while their part of the UI is on screen.
        Publishers.CombineLatest($isExpanded, $tab)
            .sink { [weak self] expanded, tab in
                self?.media.isVisible = expanded && tab == .home
                self?.mixer.isVisible = expanded && tab == .mixer
            }
            .store(in: &cancellables)

        // Not in `--snapshot` runs: setPreview changes the battery after init and would fire alerts.
        if !CommandLine.arguments.contains("--snapshot") {
            Publishers.CombineLatest(battery.$level, battery.$isPluggedIn)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] level, isPluggedIn in
                    guard let self, self.battery.hasBattery else { return }
                    if let event = self.batteryAlerts.observe(level: level, isPluggedIn: isPluggedIn) {
                        self.show(event, for: 3)
                    }
                }
                .store(in: &cancellables)
        }

        settings.$compactSideWidth
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in self?.showWidthPreview() }
            .store(in: &cancellables)

        media.$nowPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self, self.trackDetector.observe(state), let state else { return }
                if !self.isExpanded { self.showTrackBanner(state) }
            }
            .store(in: &cancellables)

        $isExpanded
            .filter { $0 }
            .sink { [weak self] _ in self?.clearTrackBanner() }
            .store(in: &cancellables)

        timer.onFinish = { [weak self] in
            self?.show(.timerFinished, for: 5)
        }
    }

    func setHiddenForFullScreen(_ hidden: Bool) {
        if isHiddenForFullScreen != hidden { isHiddenForFullScreen = hidden }
    }

    func updateNotchSize(_ size: CGSize) {
        if size != notchSize { notchSize = size }
    }

    func show(_ event: TransientEvent, for seconds: TimeInterval) {
        transientWork?.cancel()
        withAnimation(.notchActivity) { transient = event }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.notchActivity) { self?.transient = nil }
        }
        transientWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Shows the width preview and restarts its 2 s timeout.
    private func showWidthPreview() {
        widthPreviewWork?.cancel()
        withAnimation(.notchActivity) { isWidthPreviewActive = true }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.notchActivity) { self?.isWidthPreviewActive = false }
        }
        widthPreviewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Shows the track-change banner and restarts its 4 s timeout.
    private func showTrackBanner(_ now: NowPlaying) {
        trackBannerWork?.cancel()
        withAnimation(.notchActivity) { trackBanner = now }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.notchActivity) { self?.trackBanner = nil }
        }
        trackBannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    /// Preview hook for `--snapshot`: sets or clears the banner without the 4 s timeout.
    func setPreviewTrackBanner(_ now: NowPlaying?) {
        trackBannerWork?.cancel()
        trackBanner = now
    }

    private func clearTrackBanner() {
        trackBannerWork?.cancel()
        if trackBanner != nil { withAnimation(.notchActivity) { trackBanner = nil } }
    }

    var compactActivity: CompactActivity? {
        if isWidthPreviewActive { return .widthPreview }
        if let transient { return .transient(transient) }
        if let item = notifications.active { return .notification(item) }
        if let trackBanner { return .trackChange(trackBanner) }
        if timer.isActive { return .timer }
        if let event = calendar.eventToRemind() { return .event(event) }
        if let now = media.nowPlaying, now.isPlaying { return .media }
        return nil
    }

    /// Side widths for the compact island, clamped so a notification still fits the panel.
    static func sideWidths(base: CGFloat, notchWidth: CGFloat, panelWidth: CGFloat) -> (compact: CGFloat, notification: CGFloat) {
        let maxSide = (panelWidth - notchWidth - 2 * collapsedTopRadius) / 2
        return (min(base, maxSide), min((base * 130 / 64).rounded(), maxSide))
    }

    var compactSideWidth: CGFloat {
        let widths = Self.sideWidths(base: settings.compactSideWidth, notchWidth: notchSize.width, panelWidth: Self.panelWidth)
        if case .notification = compactActivity { return widths.notification }
        return widths.compact
    }

    /// Called right before the island opens: a fresh notification opens its tab.
    func prepareForExpand() {
        // Always reopen on Home (reset here, not on collapse, so the closing animation keeps its content).
        tab = .home
        if notifications.active != nil {
            tab = .notifications
            notifications.dismissActive()
        }
    }

    var topRadius: CGFloat {
        isExpanded ? Self.expandedTopRadius : Self.collapsedTopRadius
    }

    /// Height the banner adds below the notch strip.
    static let trackBannerExtra: CGFloat = 44

    var bottomRadius: CGFloat {
        if isExpanded { return 32 }
        if case .trackChange = compactActivity { return 16 }
        return 10
    }

    /// Size of the black island shape (including the top "ears").
    var shapeSize: CGSize {
        if isExpanded { return Self.expandedSize }
        let ears = 2 * Self.collapsedTopRadius
        if case .trackChange = compactActivity {
            let width = max(notchSize.width + 2 * compactSideWidth + ears, 320)
            return CGSize(width: width, height: notchSize.height + Self.trackBannerExtra)
        }
        if compactActivity != nil {
            return CGSize(width: notchSize.width + 2 * compactSideWidth + ears, height: notchSize.height)
        }
        return CGSize(width: notchSize.width + ears, height: notchSize.height)
    }
}

extension Animation {
    static let notchOpen = Animation.spring(duration: 0.42, bounce: 0.2)
    static let notchClose = Animation.spring(duration: 0.32, bounce: 0)
    static let notchActivity = Animation.smooth(duration: 0.38)
}
