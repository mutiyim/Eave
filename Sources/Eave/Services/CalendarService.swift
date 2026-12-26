import AppKit
import EventKit

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: NSColor
    let location: String?
    /// Video-call link found in the event (Zoom, Meet, Teams, Webex), if any.
    let joinURL: URL?

    func isHappening(at date: Date = Date()) -> Bool { start <= date && date < end }
}

/// Names each event twice: when it comes near and when it starts.
struct EventAnnouncer {
    private var announced: Set<String> = []

    mutating func shouldAnnounce(_ event: CalendarEvent, at date: Date) -> Bool {
        announced.insert("\(event.id)-\(event.isHappening(at: date))").inserted
    }
}

/// Today's and tomorrow's events from the system calendar (EventKit).
/// Access is requested only when the user presses the button in the Calendar tab.
final class CalendarService: ObservableObject {
    enum Access { case notDetermined, granted, denied }

    /// An event counts as "upcoming" this long before it starts...
    static let reminderLead: TimeInterval = 10 * 60
    /// ...and keeps showing for this long after it started.
    static let reminderTail: TimeInterval = 5 * 60

    @Published private(set) var access: Access
    @Published private(set) var events: [CalendarEvent] = []

    private let store = EKEventStore()
    private var ticker: Timer?
    private var isPreview = false

    init() {
        access = Self.currentAccess()
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .EKEventStoreChanged, object: store)
        // Re-read every 30 s so "in 5m" labels and reminders stay current.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.objectWillChange.send()
            self?.reload()
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        reload()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.access = granted ? .granted : .denied
                self?.reload()
            }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    @objc private func storeChanged() {
        reload()
    }

    /// Picks up a change made in System Settings.
    func refreshAccess() {
        guard !isPreview, Self.currentAccess() != access else { return }
        reload()
    }

    func reload() {
        guard !isPreview else { return }
        let status = Self.currentAccess()
        if status != access { access = status }
        guard access == .granted else {
            if !events.isEmpty { events = [] }
            return
        }

        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: startOfToday) else { return }
        let predicate = store.predicateForEvents(withStart: startOfToday, end: end, calendars: nil)

        let upcoming = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map(Self.makeEvent)

        if upcoming != events { events = upcoming }
    }

    /// The timed event to surface in the compact island, if one starts soon or just started.
    func eventToRemind(at date: Date = Date()) -> CalendarEvent? {
        events.first { event in
            guard !event.isAllDay else { return false }
            let untilStart = event.start.timeIntervalSince(date)
            return untilStart <= Self.reminderLead && untilStart > -Self.reminderTail && event.end > date
        }
    }

    /// Replaces the events with fixed data (used by `--snapshot`).
    func setPreviewEvents(_ events: [CalendarEvent]) {
        isPreview = true
        access = .granted
        self.events = events
    }

    // MARK: - Mapping

    private static func makeEvent(_ event: EKEvent) -> CalendarEvent {
        CalendarEvent(
            id: "\(event.eventIdentifier ?? UUID().uuidString)-\(event.startDate.timeIntervalSince1970)",
            title: event.title?.isEmpty == false ? event.title : String(localized: "Untitled event"),
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            color: event.calendar?.color ?? .systemBlue,
            location: event.location?.isEmpty == false ? event.location : nil,
            joinURL: joinURL(for: event)
        )
    }

    private static let meetingHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"]

    /// Schemes the Join button may open. Anyone can send a calendar invite, so
    /// a link must be a web link (or Zoom's app link) to a known meeting host;
    /// any other scheme could hand the link to an arbitrary app.
    private static let meetingSchemes: Set<String> = ["https", "zoommtg"]

    static func isMeetingLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), meetingSchemes.contains(scheme),
              let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static func joinURL(for event: EKEvent) -> URL? {
        let isMeeting = isMeetingLink
        if let url = event.url, isMeeting(url) { return url }

        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).first(where: isMeeting)
    }
}

extension CalendarEvent {
    /// "in 12m", "in 1h 5m", "now", or "" once it is far away.
    func relativeLabel(at date: Date = Date()) -> String {
        if isHappening(at: date) { return String(localized: "now") }
        let minutes = Int((start.timeIntervalSince(date) / 60).rounded(.up))
        if minutes <= 0 { return String(localized: "now") }
        if minutes < 60 { return String(localized: "in \(minutes)m") }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? String(localized: "in \(hours)h") : String(localized: "in \(hours)h \(rest)m")
    }

    var timeRangeText: String {
        if isAllDay { return String(localized: "All day") }
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
    }
}
