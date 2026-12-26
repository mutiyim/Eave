import SwiftUI

struct NotificationsTabView: View {
    @ObservedObject var service: NotificationService
    let settings: SettingsStore

    var body: some View {
        if !service.isTrusted {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge").foregroundStyle(.white.opacity(0.5))
                    Text("Show notifications in the notch")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .font(.system(size: 13, weight: .medium))
                Text("Eave reads banners on screen. It needs the Accessibility permission.")
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.4))
                HStack(spacing: 8) {
                    PillButton(title: String(localized: "Allow Accessibility"), symbol: nil, tint: .blue, action: service.requestAccess)
                    PillButton(title: String(localized: "Open Settings"), symbol: nil, tint: .white, action: service.openPrivacySettings)
                }
            }
        } else if service.history.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "bell.slash")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.4))
                Text("No notifications yet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        } else {
            list
        }
    }

    /// Nil when the sender is unknown: there is nothing to mute it by.
    private func muteAction(for item: NotificationItem) -> (() -> Void)? {
        guard let bundleID = item.bundleID else { return nil }
        return { settings.mutedApps[bundleID] = item.appName ?? bundleID }
    }

    private var list: some View {
        let rows = VStack(spacing: 2) {
            ForEach(service.history.prefix(20)) { item in
                NotificationRow(item: item, onMute: muteAction(for: item)) { service.open(item) }
            }
        }
        return VStack(spacing: 4) {
            HStack {
                Text("\(service.history.count) recent")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                Button("Clear", action: service.clearHistory)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 8)
            ViewThatFits(in: .vertical) {
                rows.frame(maxHeight: .infinity, alignment: .top)
                ScrollView(.vertical, showsIndicators: false) { rows }
            }
        }
    }
}

private struct NotificationRow: View {
    let item: NotificationItem
    let onMute: (() -> Void)?
    let onOpen: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AppIconView(icon: item.icon, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Self.shortAge(of: item.date))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                        .fixedSize()
                    if let onMute, isHovered {
                        Button(action: onMute) {
                            Image(systemName: "bell.slash.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(width: 20, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(muteTitle)
                        .accessibilityLabel(muteTitle)
                    }
                }
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(isHovered ? 3 : 1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(isHovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.snappy(duration: 0.2)) { isHovered = hovering }
        }
        .onTapGesture(perform: onOpen)
    }

    private var muteTitle: String {
        String(localized: "Mute \(item.appName ?? "")")
    }

    /// "now", "4m", "2h", or a time for older ones.
    static func shortAge(of date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return String(localized: "now") }
        if seconds < 3600 { return String(localized: "\(Int(seconds / 60))m") }
        if seconds < 6 * 3600 { return String(localized: "\(Int(seconds / 3600))h") }
        return date.formatted(date: .omitted, time: .shortened)
    }
}
