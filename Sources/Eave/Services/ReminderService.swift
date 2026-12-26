import AppKit
import EventKit

struct ReminderItem: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date
    /// False when only a day is set.
    let hasTime: Bool
    let list: String?
    let color: NSColor

    func isOverdue(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        hasTime ? due < date : due < calendar.startOfDay(for: date)
    }

    /// Today's first, by time and then those without one; after them the overdue, newest first.
    static func sorted(_ items: [ReminderItem], at date: Date = Date(), calendar: Calendar = .current) -> [ReminderItem] {
        let today = calendar.startOfDay(for: date)
        let current = items.filter { $0.due >= today }
            .sorted { ($0.hasTime ? 0 : 1, $0.due, $0.title) < ($1.hasTime ? 0 : 1, $1.due, $1.title) }
        let older = items.filter { $0.due < today }.sorted { ($1.due, $0.title) < ($0.due, $1.title) }
        return current + older
    }
}

/// Open reminders that are due today or overdue. Off until the user turns them on
/// in Settings, because macOS asks for access.
final class ReminderService: ObservableObject {
    /// How long a tick can be taken back before it is saved.
    static let undoTime: TimeInterval = 3

    @Published private(set) var access: CalendarService.Access
    @Published private(set) var items: [ReminderItem] = []
    /// Ticked, but not saved yet.
    @Published private(set) var completing: Set<String> = []

    private let store = EKEventStore()
    private var isEnabled = false
    private var isPreview = false
    private var pending: [String: DispatchWorkItem] = [:]
    /// Tells a late answer from the latest one.
    private var request = 0

    init() {
        access = Self.currentAccess()
        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.reload() }
        }
    }

    private static func currentAccess() -> CalendarService.Access {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        reload()
    }

    func requestAccess() {
        guard Self.currentAccess() == .notDetermined else { return reload() }
        store.requestFullAccessToReminders { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func openRemindersApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    func reload() {
        guard !isPreview else { return }
        let status = Self.currentAccess()
        if status != access { access = status }
        request += 1
        guard isEnabled, access == .granted,
              let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        else {
            if !items.isEmpty { items = [] }
            return
        }
        let current = request
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: tomorrow, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            let found = ReminderItem.sorted((reminders ?? []).compactMap(Self.makeItem).filter { $0.due < tomorrow })
            DispatchQueue.main.async {
                guard let self, self.request == current, found != self.items else { return }
                self.items = found
            }
        }
    }

    /// Ticks a reminder, or takes the tick back while it isn't saved.
    func toggle(_ item: ReminderItem) {
        if let work = pending.removeValue(forKey: item.id) {
            work.cancel()
            completing.remove(item.id)
            return
        }
        completing.insert(item.id)
        guard !isPreview else { return }
        let work = DispatchWorkItem { [weak self] in self?.save(item.id) }
        pending[item.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoTime, execute: work)
    }

    /// Saves ticks that are still waiting when Eave quits.
    func tearDown() {
        for id in Array(pending.keys) { save(id) }
    }

    private func save(_ id: String) {
        pending.removeValue(forKey: id)?.cancel()
        if let reminder = store.calendarItem(withIdentifier: id) as? EKReminder {
            reminder.isCompleted = true
            do {
                try store.save(reminder, commit: true)
                items.removeAll { $0.id == id }
            } catch {
                store.reset() // forget the unsaved change, so the reminder shows as it is
                DiagnosticsLog.write("reminder not saved")
            }
        }
        completing.remove(id)
        reload()
    }

    private static func makeItem(_ reminder: EKReminder) -> ReminderItem? {
        guard let components = reminder.dueDateComponents, let due = Calendar.current.date(from: components) else { return nil }
        return ReminderItem(id: reminder.calendarItemIdentifier,
                            title: reminder.title?.isEmpty == false ? reminder.title : String(localized: "Untitled reminder"),
                            due: due, hasTime: components.hour != nil,
                            list: reminder.calendar?.title, color: reminder.calendar?.color ?? .systemOrange)
    }

    /// Fixed reminders for `--snapshot`.
    func setPreview(_ items: [ReminderItem], completing: Set<String> = []) {
        isPreview = true
        access = .granted
        self.items = items
        self.completing = completing
    }
}
