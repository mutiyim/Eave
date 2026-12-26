import AppKit
import Combine
import SwiftUI

/// A short-lived event shown in the compact island (e.g. charger plugged in).
enum TransientEvent: Equatable {
    case charging(level: Int)
    case unplugged(level: Int)
    case lowBattery(level: Int)
    case timerFinished
    case headphones(AudioDevice, battery: Int?)
    case headphonesLow(AudioDevice, battery: Int)
    case microphone(isOn: Bool)
    case capsLock(isOn: Bool)
    case awakeEnded(isBatteryLow: Bool)
    case updated(version: String)
    /// The microphone in use has no control Eave could turn off.
    case microphoneStaysOn
    case screenshots([URL])
    case downloads([URL])

    /// Title and subtitle, for the ones that need words.
    var banner: (title: String, subtitle: String)? {
        func files(_ urls: [URL]) -> String {
            urls.count == 1 ? urls[0].lastPathComponent : String(localized: "\(urls.count) files")
        }
        switch self {
        case .headphones(let device, _): return (device.name, String(localized: "Connected"))
        case .headphonesLow(let device, _): return (device.name, String(localized: "Low battery"))
        case .awakeEnded(let isBatteryLow):
            return (String(localized: "Your Mac can sleep again"),
                    isBatteryLow ? String(localized: "Low battery") : String(localized: "The time is up"))
        case .updated(let version): return (String(localized: "Eave was updated"), String(localized: "Version \(version)"))
        case .microphoneStaysOn:
            return (String(localized: "The microphone is still on"), String(localized: "Eave can't turn this one off."))
        case .screenshots(let urls): return (files(urls), String(localized: "Added to the shelf"))
        case .downloads(let urls): return (files(urls), String(localized: "Download finished"))
        case .charging, .unplugged, .lowBattery, .timerFinished, .microphone, .capsLock: return nil
        }
    }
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
    /// Nothing else to show, but the microphone is off.
    case microphoneOff
    /// Nothing else to show, but the Mac is kept awake.
    case awake
    case stopwatch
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
        case .microphoneOff: return "microphoneOff"
        case .awake: return "awake"
        case .stopwatch: return "stopwatch"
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
    var isMenuOpen = false
    var holdsIslandOpen: Bool { isDraggingFromShelf || isMenuOpen || airDrop.isSending }

    let media = MediaService()
    let battery = BatteryService()
    let timer = TimerService()
    let stopwatch = Stopwatch()
    let keepAwake = KeepAwake()
    let installer = UpdateInstaller()
    let calendar = CalendarService()
    let reminders = ReminderService()
    let capsLock = CapsLockMonitor()
    let notifications = NotificationService()
    let mixer = MixerService()
    let audioDevices = AudioDevices()
    let microphone = MicrophoneService()
    let fileAlerts = FileAlerts()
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
        stopwatch.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        keepAwake.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        calendar.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        notifications.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        mixer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        audioDevices.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        microphone.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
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
                    self.keepAwake.batteryChanged(level: level, isPluggedIn: isPluggedIn)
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

    /// Not in `init`, for the same reason: this watches folders and can turn microphones off.
    func startAlerts() {
        audioDevices.onConnect = { [weak self] device, details in
            MainActor.assumeIsolated {
                guard let self, self.settings.showHeadphones else { return }
                var device = device
                if details.isSpeaker { device.symbol = "hifispeaker.fill" }
                self.show(.headphones(device, battery: details.battery), for: 4)
            }
        }

        audioDevices.onLowBattery = { [weak self] device, details in
            MainActor.assumeIsolated {
                guard let battery = details.battery else { return }
                var device = device
                if details.isSpeaker { device.symbol = "hifispeaker.fill" }
                self?.show(.headphonesLow(device, battery: battery), for: 6)
            }
        }
        settings.$showHeadphones
            .sink { [weak self] in self?.audioDevices.setBatteryChecks($0) }
            .store(in: &cancellables)

        capsLock.onChange = { [weak self] in self?.show(.capsLock(isOn: $0), for: 1.5) }
        settings.$showCapsLock.combineLatest(notifications.$isTrusted) { $0 && $1 }
            .sink { [weak self] in self?.capsLock.setEnabled($0) }
            .store(in: &cancellables)

        settings.$showReminders
            .sink { [weak self] in self?.reminders.setEnabled($0) }
            .store(in: &cancellables)

        keepAwake.onEnd = { [weak self] isBatteryLow in
            MainActor.assumeIsolated { self?.show(.awakeEnded(isBatteryLow: isBatteryLow), for: 5) }
        }

        microphone.start()
        microphone.onLost = { [weak self] in MainActor.assumeIsolated { self?.show(.microphone(isOn: true), for: 3) } }

        fileAlerts.onScreenshots = { [weak self] urls in
            guard let self else { return }
            let left = self.shelf.addScreenshots(urls)
            let added = urls.filter { !left.contains($0) }
            if !added.isEmpty { self.show(.screenshots(added), for: 4) }
        }
        fileAlerts.onDownloads = { [weak self] in self?.show(.downloads($0), for: 5) }
        settings.$screenshotsToShelf.combineLatest(settings.$fileShelf) { $0 && $1 }
            .sink { [weak self] in self?.fileAlerts.setScreenshots($0) }
            .store(in: &cancellables)
        settings.$showDownloads
            .sink { [weak self] in self?.fileAlerts.setDownloads($0) }
            .store(in: &cancellables)
    }

    /// Newer versions install themselves, unless that is switched off.
    func startUpdates() {
        installer.isQuiet = { [weak self] in
            MainActor.assumeIsolated { self?.canRestartUnnoticed ?? false }
        }
        Task { [weak self] in
            guard let self else { return }
            if let version = await self.installer.start() { self.show(.updated(version: version), for: 5) }
            Publishers.CombineLatest3(self.updates.$available, self.settings.$checkForUpdates, self.settings.$installUpdates)
                .sink { [weak self] update, checks, installs in
                    self?.installer.consider(update, isAutomatic: checks && installs)
                }
                .store(in: &self.cancellables)
            self.updates.startAutomaticChecks { [settings = self.settings] in settings.checkForUpdates }
        }
    }

    /// A restart ends timers, turns the microphone back on and gives apps their full
    /// volume for a moment, so it waits until none of that matters.
    private var canRestartUnnoticed: Bool {
        !isExpanded && !isFileDrag && !holdsIslandOpen && !timer.isActive && !stopwatch.isActive
            && !keepAwake.isOn && !microphone.isMuted && media.nowPlaying?.isPlaying != true
            && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    func toggleMicrophone() {
        microphone.toggle { [weak self] isMuted in
            MainActor.assumeIsolated {
                if let isMuted {
                    self?.show(.microphone(isOn: !isMuted), for: 1.5)
                } else {
                    self?.show(.microphoneStaysOn, for: 4)
                }
            }
        }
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
        guard !Snapshot.isRendering else { return }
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
            if stopwatch.isActive { stopwatch.toggle() } else if timer.isActive { timer.toggle() } else { timer.start(minutes: Double(settings.customTimerMinutes)) }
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
        if stopwatch.isActive { return .stopwatch }
        if let event = calendar.eventToRemind() { return .event(event) }
        if let now = media.nowPlaying, now.isPlaying { return .media }
        if microphone.isMuted { return .microphoneOff }
        if keepAwake.isOn { return .awake }
        return nil
    }

    /// Side widths for the compact island, clamped so a notification still fits the panel.
    static func sideWidths(base: CGFloat, notchWidth: CGFloat, panelWidth: CGFloat) -> (compact: CGFloat, notification: CGFloat) {
        let maxSide = (panelWidth - notchWidth - 2 * collapsedTopRadius) / 2
        return (min(base, maxSide), min((base * 130 / 64).rounded(), maxSide))
    }

    private var sideWidths: (compact: CGFloat, notification: CGFloat) {
        Self.sideWidths(base: settings.compactSideWidth, notchWidth: notchSize.width, panelWidth: Self.panelWidth)
    }

    /// The width from Settings, or more when the activity needs it.
    var compactSideWidth: CGFloat {
        let widths = sideWidths
        guard let activity = compactActivity else { return widths.compact }
        switch activity {
        case .level: return max(widths.compact, Self.levelSideWidth)
        case .notification(let item) where fitsBesideNotch(item): return widths.notification
        default:
            let leading = 22 + CGFloat(badges(for: activity).count) * IslandLayout.badgeWidth
            let trailing = trailingText(for: activity).map { IslandLayout.width($0, IslandLayout.stripFont) } ?? 0
            return max(widths.compact, max(leading, trailing) + IslandLayout.sideInset)
        }
    }

    /// The short text right of the notch.
    func trailingText(for activity: CompactActivity) -> String? {
        switch activity {
        case .transient(.charging(let level)), .transient(.unplugged(let level)), .transient(.lowBattery(let level)):
            return String(localized: "\(level)%")
        case .transient(.headphones(_, let battery)): return battery.map { String(localized: "\($0)%") }
        case .transient(.headphonesLow(_, let battery)): return String(localized: "\(battery)%")
        case .transient(.capsLock(let isOn)): return isOn ? String(localized: "On") : String(localized: "Off")
        case .transient(.timerFinished): return String(localized: "Done")
        case .transient(.microphone(let isOn)): return isOn ? String(localized: "On") : String(localized: "Off")
        case .microphoneOff: return String(localized: "Off")
        case .timer: return timer.remaining.clockString
        case .stopwatch: return stopwatch.elapsed.clockString
        // Until when; without an end there is nothing to say.
        case .awake: return keepAwake.endDate?.formatted(date: .omitted, time: .shortened)
        case .event(let event), .eventBanner(let event): return event.relativeLabel()
        case .level, .widthPreview, .notification, .trackChange, .media,
             .transient(.microphoneStaysOn), .transient(.screenshots), .transient(.downloads),
             .transient(.awakeEnded), .transient(.updated): return nil
        }
    }

    /// Small reminders beside every other activity.
    enum Badge { case microphoneOff, awake }

    func badges(for activity: CompactActivity) -> [Badge] {
        var badges: [Badge] = []
        switch activity {
        case .microphoneOff, .transient(.microphone), .transient(.microphoneStaysOn): break
        default: if microphone.isMuted { badges.append(.microphoneOff) }
        }
        if keepAwake.isOn, activity != .awake { badges.append(.awake) }
        return badges
    }

    func fitsBesideNotch(_ item: NotificationItem) -> Bool {
        IslandLayout.fitsBesideNotch(title: item.title, body: item.compactBody, side: sideWidths.notification,
                                     badges: badges(for: .notification(item)).count)
    }

    /// What the island shows below the notch, if the activity needs more than the strip.
    func banner(for activity: CompactActivity) -> (title: String, subtitle: String)? {
        switch activity {
        case .trackChange(let track):
            // The live track when it still matches, so late metadata shows up in place.
            let live = media.nowPlaying.flatMap { $0.isSameTrack(as: track) ? $0 : nil } ?? track
            return (live.title, live.artist)
        case .eventBanner(let event): return (event.title, event.timeRangeText)
        case .transient(let event): return event.banner
        case .notification(let item) where !fitsBesideNotch(item):
            return (item.title, item.compactBody.split(whereSeparator: \.isNewline).joined(separator: " "))
        default: return nil
        }
    }

    /// Only a message is worth a second line.
    func bannerLines(for activity: CompactActivity) -> Int {
        if case .notification = activity { return 2 }
        return 1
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
        // Opening the island on a file's banner is how to get hold of the file.
        if settings.fileShelf, let files = bannerFiles {
            shelf.add(files)
            withTransaction(instant) { tab = .shelf }
            return
        }
        withTransaction(instant) { tab = hasNotification ? .notifications : .home }
        if hasNotification { notifications.dismissActive() }
    }

    private var bannerFiles: [URL]? {
        switch transient {
        case .downloads(let urls), .screenshots(let urls): return urls
        default: return nil
        }
    }

    var topRadius: CGFloat {
        isExpanded ? Self.expandedTopRadius : Self.collapsedTopRadius
    }

    var bottomRadius: CGFloat {
        if isExpanded { return 32 }
        if let activity = compactActivity, banner(for: activity) != nil { return 16 }
        return 10
    }

    /// Size of the black island shape (including the top "ears").
    var shapeSize: CGSize {
        if isExpanded { return Self.expandedSize }
        let ears = 2 * Self.collapsedTopRadius
        guard let activity = compactActivity else {
            return CGSize(width: notchSize.width + ears, height: notchSize.height)
        }
        let strip = notchSize.width + 2 * compactSideWidth + ears
        guard let banner = banner(for: activity) else { return CGSize(width: strip, height: notchSize.height) }
        let layout = IslandLayout.banner(title: banner.title, subtitle: banner.subtitle, strip: strip,
                                         maxLines: bannerLines(for: activity))
        return CGSize(width: layout.width, height: notchSize.height + IslandLayout.bannerHeight
            + CGFloat(layout.lines - 1) * IslandLayout.bannerLineHeight)
    }
}
