import SwiftUI

struct CalendarTabView: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var reminders: ReminderService

    var body: some View {
        // Side by side, so neither pushes the other out of the short island.
        Group {
            if reminders.items.isEmpty {
                events
            } else if calendar.access == .granted, calendar.events.isEmpty {
                reminderList
            } else {
                HStack(alignment: .top, spacing: 12) {
                    events.frame(maxWidth: .infinity)
                    reminderList.frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear(perform: reminders.reload)
    }

    @ViewBuilder
    private var events: some View {
        switch calendar.access {
        case .notDetermined:
            message(symbol: "calendar", title: String(localized: "See your upcoming events here"),
                    button: String(localized: "Allow Calendar Access"), action: calendar.requestAccess)
        case .denied:
            message(symbol: "calendar.badge.exclamationmark", title: String(localized: "Calendar access is turned off"),
                    button: String(localized: "Open Settings"), action: calendar.openPrivacySettings)
        case .granted:
            if calendar.events.isEmpty {
                message(symbol: "checkmark.circle", title: String(localized: "Nothing else today or tomorrow"),
                        button: String(localized: "Open Calendar"), action: calendar.openCalendarApp)
            } else {
                eventList
            }
        }
    }

    private var eventList: some View {
        list {
            ForEach(calendar.events.prefix(10)) { event in
                EventRow(event: event, isNarrow: !reminders.items.isEmpty, onOpen: calendar.openCalendarApp)
            }
        }
    }

    private var reminderList: some View {
        list {
            ForEach(reminders.items.prefix(20)) { item in
                ReminderRow(item: item, isDone: reminders.completing.contains(item.id),
                            onToggle: { reminders.toggle(item) }, onOpen: reminders.openRemindersApp)
            }
        }
    }

    /// A plain list when it fits; scrolls only when there are more rows than room.
    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        let rows = VStack(spacing: 2, content: content)
        return ViewThatFits(in: .vertical) {
            rows.frame(maxHeight: .infinity, alignment: .top)
            ScrollView(.vertical, showsIndicators: false) { rows }
        }
    }

    private func message(symbol: String, title: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(.white.opacity(0.5))
                Text(title).foregroundStyle(.white.opacity(0.6))
            }
            .font(.system(size: 13, weight: .medium))
            PillButton(title: button, symbol: nil, tint: .red, action: action)
        }
    }
}

private struct ReminderRow: View {
    let item: ReminderItem
    let isDone: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    @State private var isHovered = false

    /// The time for today, the day for older ones, nothing for "sometime today".
    private var dueLabel: String? {
        if Calendar.current.isDateInToday(item.due) {
            return item.hasTime ? item.due.formatted(date: .omitted, time: .shortened) : nil
        }
        if Calendar.current.isDateInYesterday(item.due) { return String(localized: "Yesterday") }
        return item.due.formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(Color(nsColor: item.color))
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressButtonStyle(scale: 0.9))
            .accessibilityLabel(Text("Complete \(item.title)"))
            .accessibilityAddTraits(isDone ? .isSelected : [])

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .strikethrough(isDone)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let dueLabel {
                        Text(dueLabel).foregroundStyle(item.isOverdue() ? AnyShapeStyle(.red) : AnyShapeStyle(.white.opacity(0.55)))
                    }
                    if let list = item.list { Text(list).lineLimit(1) }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
            }
            .opacity(isDone ? 0.5 : 1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(isHovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
    }
}

private struct EventRow: View {
    let event: CalendarEvent
    /// Next to the reminders there is only half the room.
    let isNarrow: Bool
    let onOpen: () -> Void
    @State private var isHovered = false

    private var showsCountdown: Bool {
        guard !event.isAllDay else { return false }
        if event.isHappening() { return !isNarrow || event.joinURL == nil }
        guard Calendar.current.isDateInToday(event.start) else { return false }
        return !isNarrow || (event.joinURL == nil && event.start.timeIntervalSinceNow < 3600)
    }

    private var dayLabel: String? {
        if Calendar.current.isDateInToday(event.start) || event.isHappening() { return nil }
        if Calendar.current.isDateInTomorrow(event.start) { return String(localized: "Tomorrow") }
        return event.start.formatted(.dateTime.weekday(.abbreviated))
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: event.color))
                .frame(width: 3, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let dayLabel { Text(dayLabel).fontWeight(.semibold) }
                    Text(event.timeRangeText).lineLimit(1)
                    if let location = event.location, event.joinURL == nil, !isNarrow {
                        Text("· \(location)").lineLimit(1)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
            }

            Spacer(minLength: 8)

            if showsCountdown {
                Text(event.relativeLabel())
                    .lineLimit(1).fixedSize()
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(event.isHappening() ? Color(nsColor: event.color) : .white.opacity(0.5))
            }
            if let url = event.joinURL {
                PillButton(title: String(localized: "Join"), symbol: "video.fill", tint: .green) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(isHovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onOpen)
    }
}
