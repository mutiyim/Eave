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
    /// A volume or brightness key was pressed.
    case level(LevelReading)
    case transient(TransientEvent)
    case notification(NotificationItem)
    /// A new song started: the island grows downward for a few seconds.
    case trackChange(NowPlaying)
    /// A meeting is near or starting: the island grows downward to name it.
    case eventBanner(CalendarEvent)
    case timer
    case event(CalendarEvent)
    case media
    /// Shown while the width slider moves, so the change is visible live.
    case widthPreview

    var id: String {
        switch self {
        // Same id while a key repeats, so only the bar moves.
        case .level(let l): return "level-\(l.kind.rawValue)"
        case .transient(let e): return "transient-\(e)"
        case .notification(let n): return "notification-\(n.id)"
        case .trackChange(let n): return "track-\(n.trackKey)"
        case .eventBanner(let e): return "eventBanner-\(e.id)"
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
        case home, shelf, notifications, mixer, calendar, timer
        var id: String { rawValue }
        /// Read out by VoiceOver for the tab button.
        var title: String {
            switch self {
            case .home: return String(localized: "Home")
            case .shelf: return String(localized: "Shelf")
            case .notifications: return String(localized: "Notifications")
            case .mixer: return String(localized: "Mixer")
            case .calendar: return String(localized: "Calendar")
            case .timer: return String(localized: "Timer")
            }
        }
        /// Tabs left of the notch.
        static let leftTabs: [Tab] = [.home, .shelf]
        /// Tabs right of the notch, so neither side runs under it.
        static let rightTabs: [Tab] = [.notifications, .calendar, .timer, .mixer]
        /// Left to right as the header shows them.
        static let displayOrder = leftTabs + rightTabs
        /// Where this tab's content rests while `selected` is showing:
        /// -1 to its left, 0 in place, 1 to its right.
        func side(of selected: Tab) -> Int {
            let order = Self.displayOrder
            return (order.firstIndex(of: self)! - order.firstIndex(of: selected)!).signum()
        }
        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .shelf: return "tray.fill"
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
    /// Narrowest side that fits the level bar and its percentage.
    static let levelSideWidth: CGFloat = 100
    /// Narrowest side that fits "10 dk sonra", scaled down.
    static let eventSideWidth: CGFloat = 56

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    /// Sideways shift and downward stretch of the compact island during a swipe.
    @Published var swipeHint = CGSize.zero
    /// True while the frontmost app is full screen on the island's display.
    @Published private(set) var isHiddenForFullScreen = false
    @Published private(set) var notchSize = CGSize(width: 185, height: 32)
    @Published private(set) var transient: TransientEvent?
    @Published private(set) var isWidthPreviewActive = false
    @Published private(set) var trackBanner: NowPlaying?
    @Published private(set) var eventBanner: CalendarEvent?
    @Published private(set) var level: LevelReading?
    /// A file is being dragged, so the shelf shows its drop targets.
    @Published private(set) var isFileDrag = false
    @Published private(set) var dragOffersAirDrop = false
    @Published var dropTarget: DropTarget?
    /// These keep the island open while the pointer is elsewhere.
    var isDraggingFromShelf = false
    var isShelfMenuOpen = false
    var holdsIslandOpen: Bool { isDraggingFromShelf || isShelfMenuOpen || airDrop.isSending }

    let media = MediaService()
    let battery = BatteryService()
    let timer = TimerService()
    let calendar = CalendarService()
    let notifications = NotificationService()
    let mixer = MixerService()
    let levelKeys = LevelKeyService()
    /// In memory for `--snapshot`, so snapshot runs never touch the real shelf.
    let shelf = ShelfStore(directory: CommandLine.arguments.contains("--snapshot") ? nil : ShelfStore.defaultDirectory)
    let airDrop = AirDrop()
    /// Checks on its own only once the app delegate starts it, never in `--snapshot` runs.
    let updates = UpdateChecker(defaults: CommandLine.arguments.contains("--snapshot") ? nil : .standard)
    /// Not applied in `--snapshot` runs, which must not touch Login Items.
    let launchAtLogin = LaunchAtLoginService(applyDefault: !CommandLine.arguments.contains("--snapshot"))
    /// In memory for `--snapshot`, so snapshot runs never touch real preferences.
    let settings = SettingsStore(defaults: CommandLine.arguments.contains("--snapshot") ? nil : .standard)

    private var cancellables = Set<AnyCancellable>()
    private var transientWork: DispatchWorkItem?
    private var widthPreviewWork: DispatchWorkItem?
    private var trackBannerWork: DispatchWorkItem?
    private var eventBannerWork: DispatchWorkItem?
    private var levelWork: DispatchWorkItem?
    private var eventAnnouncer = EventAnnouncer()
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
        shelf.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        settings.$fileShelf
            .sink { [weak self] enabled in
                guard let self, !enabled else { return }
                self.endFileDrag()
                if self.tab == .shelf { self.tab = .home }
            }
            .store(in: &cancellables)

        settings.$mutedApps
            .sink { [weak self] in self?.notifications.setMuted(Set($0.keys)) }
            .store(in: &cancellables)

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

            // Fires at least every 30 s; delivered later, once the new events are in place.
            calendar.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.announceEventIfNeeded() }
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
            .sink { [weak self] _ in
                self?.clearTrackBanner()
                self?.setEventBanner(nil)
            }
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

    /// Not in `init`: `--snapshot` runs and tests must never tap the keyboard.
    func startLevelKeys() {
        levelKeys.isIslandHidden = { [weak self] in self?.isHiddenForFullScreen ?? true }
        levelKeys.onChange = { [weak self] in self?.showLevel($0) }
        settings.$showLevels.combineLatest(notifications.$isTrusted) { $0 && $1 }
            .sink { [weak self] in self?.levelKeys.setEnabled($0) }
            .store(in: &cancellables)
    }

    /// Shows a level and restarts its timeout.
    func showLevel(_ reading: LevelReading, for seconds: TimeInterval = 1.5) {
        levelWork?.cancel()
        // A repeat only moves the bar, which has its own animation.
        if level?.kind == reading.kind { level = reading } else { withAnimation(.notchActivity) { level = reading } }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.notchActivity) { self?.level = nil }
        }
        levelWork = work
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

    /// Not while the island can't show it: the next check tries again.
    private func announceEventIfNeeded() {
        guard !isExpanded, !isHiddenForFullScreen, let event = calendar.eventToRemind(),
              eventAnnouncer.shouldAnnounce(event, at: Date()) else { return }
        setEventBanner(event)
        let work = DispatchWorkItem { [weak self] in self?.setEventBanner(nil) }
        eventBannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    /// Stays until replaced or cleared; `--snapshot` uses it directly.
    func setEventBanner(_ event: CalendarEvent?) {
        eventBannerWork?.cancel()
        if eventBanner != event { withAnimation(.notchActivity) { eventBanner = event } }
    }

    /// What the space bar does in an island opened from the keyboard.
    func performTabAction() {
        switch tab {
        case .home: media.playPause()
        case .timer:
            if timer.isActive { timer.toggle() } else { timer.start(minutes: Double(settings.customTimerMinutes)) }
        case .shelf, .notifications, .mixer, .calendar: break
        }
    }

    var compactActivity: CompactActivity? {
        if let level { return .level(level) }
        if isWidthPreviewActive { return .widthPreview }
        if let transient { return .transient(transient) }
        if let item = notifications.active { return .notification(item) }
        if let eventBanner { return .eventBanner(eventBanner) }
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
        if case .level = compactActivity { return max(widths.compact, Self.levelSideWidth) }
        switch compactActivity {
        case .event, .eventBanner: return max(widths.compact, Self.eventSideWidth)
        default: return widths.compact
        }
    }

    /// Whether the island grows down to show a title below the notch.
    private var showsBanner: Bool {
        switch compactActivity {
        case .trackChange, .eventBanner: return true
        default: return false
        }
    }

    /// The tabs the header shows, left to right.
    var tabs: [Tab] {
        Tab.displayOrder.filter { $0 != .shelf || settings.fileShelf }
    }

    func beginFileDrag(_ pasteboard: NSPasteboard) {
        guard !isFileDrag else { return }
        dragOffersAirDrop = AirDrop.canSend(pasteboard.fileURLs)
        isFileDrag = true
    }

    func endFileDrag() {
        if isFileDrag { isFileDrag = false }
        if dropTarget != nil { dropTarget = nil }
    }

    /// Called right before the island opens: a fresh notification opens its tab.
    func prepareForExpand() {
        // Always reopen on Home (reset here, not on collapse, so the closing animation keeps its content).
        let hasNotification = notifications.active != nil
        var instant = Transaction(animation: nil)
        instant.disablesAnimations = true
        withTransaction(instant) { tab = hasNotification ? .notifications : .home }
        if hasNotification { notifications.dismissActive() }
    }

    var topRadius: CGFloat {
        isExpanded ? Self.expandedTopRadius : Self.collapsedTopRadius
    }

    /// Height the banner adds below the notch strip.
    static let trackBannerExtra: CGFloat = 44

    var bottomRadius: CGFloat {
        if isExpanded { return 32 }
        if showsBanner { return 16 }
        return 10
    }

    /// Size of the black island shape (including the top "ears").
    var shapeSize: CGSize {
        if isExpanded { return Self.expandedSize }
        let ears = 2 * Self.collapsedTopRadius
        if showsBanner {
            let width = max(notchSize.width + 2 * compactSideWidth + ears, 320)
            return CGSize(width: width, height: notchSize.height + Self.trackBannerExtra)
        }
        if compactActivity != nil {
            return CGSize(width: notchSize.width + 2 * compactSideWidth + ears, height: notchSize.height)
        }
        return CGSize(width: notchSize.width + ears, height: notchSize.height)
    }
}
