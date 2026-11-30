import AppKit
import Combine
import SwiftUI

/// A short-lived event shown in the compact island (e.g. charger plugged in).
enum TransientEvent: Equatable {
    case charging(level: Int)
    case timerFinished
}

/// What the compact (not hovered) island is currently showing, by priority.
enum CompactActivity: Equatable {
    case transient(TransientEvent)
    case notification(NotificationItem)
    case timer
    case event(CalendarEvent)
    case media

    var id: String {
        switch self {
        case .transient(let e): return "transient-\(e)"
        case .notification(let n): return "notification-\(n.id)"
        case .timer: return "timer"
        case .event(let e): return "event-\(e.id)"
        case .media: return "media"
        }
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home, notifications, mixer, calendar, timer, settings
        var id: String { rawValue }
        /// Tabs left of the notch. The rest sit right of it, so neither side
        /// runs under the notch.
        static let leftTabs: [Tab] = [.home, .notifications, .calendar, .timer]
        /// Right of the notch, before the battery.
        static let rightTabs: [Tab] = [.mixer, .settings]
        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .notifications: return "bell.fill"
            case .mixer: return "slider.horizontal.3"
            case .calendar: return "calendar"
            case .timer: return "timer"
            case .settings: return "gearshape.fill"
            }
        }
    }

    // Layout constants
    static let expandedSize = CGSize(width: 560, height: 182)
    static let compactSideWidth: CGFloat = 64
    /// Notifications need room for the sender and a bit of the message.
    static let notificationSideWidth: CGFloat = 130
    static let collapsedTopRadius: CGFloat = 6
    static let expandedTopRadius: CGFloat = 12

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    @Published private(set) var notchSize = CGSize(width: 185, height: 32)
    @Published private(set) var transient: TransientEvent?

    let media = MediaService()
    let battery = BatteryService()
    let timer = TimerService()
    let calendar = CalendarService()
    let notifications = NotificationService()
    let mixer = MixerService()
    /// Not applied in `--snapshot` runs, which must not touch Login Items.
    let launchAtLogin = LaunchAtLoginService(applyDefault: !CommandLine.arguments.contains("--snapshot"))

    private var cancellables = Set<AnyCancellable>()
    private var transientWork: DispatchWorkItem?

    init() {
        // Re-render whenever any service changes.
        media.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        battery.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        timer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        calendar.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        notifications.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        mixer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        launchAtLogin.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        // Services that poll only do so while their part of the UI is on screen.
        Publishers.CombineLatest($isExpanded, $tab)
            .sink { [weak self] expanded, tab in
                self?.media.isVisible = expanded && tab == .home
                self?.mixer.isVisible = expanded && tab == .mixer
            }
            .store(in: &cancellables)

        battery.$isPluggedIn
            .removeDuplicates()
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.show(.charging(level: self.battery.level), for: 3)
            }
            .store(in: &cancellables)

        timer.onFinish = { [weak self] in
            self?.show(.timerFinished, for: 5)
        }
    }

    func updateNotchSize(_ size: CGSize) {
        if size != notchSize { notchSize = size }
    }

    func show(_ event: TransientEvent, for seconds: TimeInterval) {
        transientWork?.cancel()
        withAnimation(.notchSpring) { transient = event }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.notchSpring) { self?.transient = nil }
        }
        transientWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    var compactActivity: CompactActivity? {
        if let transient { return .transient(transient) }
        if let item = notifications.active { return .notification(item) }
        if timer.isActive { return .timer }
        if let event = calendar.eventToRemind() { return .event(event) }
        if let now = media.nowPlaying, now.isPlaying { return .media }
        return nil
    }

    var compactSideWidth: CGFloat {
        if case .notification = compactActivity { return Self.notificationSideWidth }
        return Self.compactSideWidth
    }

    /// Called right before the island opens: a fresh notification opens its tab.
    func prepareForExpand() {
        if notifications.active != nil {
            tab = .notifications
            notifications.dismissActive()
        }
    }

    var topRadius: CGFloat {
        isExpanded ? Self.expandedTopRadius : Self.collapsedTopRadius
    }

    var bottomRadius: CGFloat {
        isExpanded ? 32 : 10
    }

    /// Size of the black island shape (including the top "ears").
    var shapeSize: CGSize {
        if isExpanded { return Self.expandedSize }
        let ears = 2 * Self.collapsedTopRadius
        if compactActivity != nil {
            return CGSize(width: notchSize.width + 2 * compactSideWidth + ears, height: notchSize.height)
        }
        return CGSize(width: notchSize.width + ears, height: notchSize.height)
    }
}

extension Animation {
    static let notchSpring = Animation.spring(response: 0.42, dampingFraction: 0.8)
}
