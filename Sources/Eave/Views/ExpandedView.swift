import SwiftUI

/// The hovered island: a header row that wraps around the notch, then the active tab.
struct ExpandedView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.notchSize.height)
            Group {
                switch model.tab {
                case .home: MediaPlayerView(media: model.media)
                case .notifications: NotificationsTabView(service: model.notifications)
                case .mixer: MixerTabView(mixer: model.mixer)
                case .calendar: CalendarTabView(calendar: model.calendar)
                case .timer: TimerTabView(timer: model.timer)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
            .padding(.top, 6)
        }
        .padding(.horizontal, NotchViewModel.expandedTopRadius)
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(NotchViewModel.Tab.leftTabs) { tab in
                    tabButton(tab)
                }
            }
            // Extra room on both sides: the visible notch is a little wider than
            // the area macOS reports.
            Spacer(minLength: model.notchSize.width + 32)
            HStack(spacing: 4) {
                ForEach(NotchViewModel.Tab.rightTabs) { tab in
                    tabButton(tab)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
    }

    private func tabButton(_ tab: NotchViewModel.Tab) -> some View {
        TabButton(symbol: tab.symbol, isSelected: model.tab == tab) {
            withAnimation(.snappy(duration: 0.25)) { model.tab = tab }
        }
        .accessibilityLabel(tab.rawValue.capitalized)
    }
}

private struct TabButton: View {
    let symbol: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .background(
                    Capsule().fill(Color.white.opacity(isSelected ? 0.18 : (isHovered ? 0.08 : 0)))
                )
                .foregroundStyle(isSelected ? .white : .white.opacity(0.6))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
