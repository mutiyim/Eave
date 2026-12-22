import SwiftUI

struct CalendarTabView: View {
    @ObservedObject var calendar: CalendarService

    var body: some View {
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

    /// A plain list when it fits; scrolls only when there are more events than room.
    private var eventList: some View {
        let rows = VStack(spacing: 2) {
            ForEach(calendar.events.prefix(10)) { event in
                EventRow(event: event, onOpen: calendar.openCalendarApp)
            }
        }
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

private struct EventRow: View {
    let event: CalendarEvent
    let onOpen: () -> Void
    @State private var isHovered = false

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
                    Text(event.timeRangeText)
                    if let location = event.location, event.joinURL == nil {
                        Text("· \(location)").lineLimit(1)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
            }

            Spacer(minLength: 8)

            if !event.isAllDay, Calendar.current.isDateInToday(event.start) || event.isHappening() {
                Text(event.relativeLabel())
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
