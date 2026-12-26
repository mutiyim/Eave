import SwiftUI

/// The hovered island: a header row that wraps around the notch, then the active tab.
struct ExpandedView: View {
    @ObservedObject var model: NotchViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabSelection

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.notchSize.height)
            // One lasting slot per tab. Its offset depends only on which side of the
            // selection it is, so content always moves in the direction of travel.
            ZStack {
                ForEach(model.tabs) { tab in
                    ZStack {
                        if tab == model.tab { content(of: tab).transition(.opacity) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .geometryGroup()
                    .offset(x: reduceMotion ? 0 : CGFloat(tab.side(of: model.tab)) * 24)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
            .padding(.top, 6)
        }
        .padding(.horizontal, NotchViewModel.expandedTopRadius)
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func content(of tab: NotchViewModel.Tab) -> some View {
        switch tab {
        case .home: MediaPlayerView(media: model.media)
        case .shelf: ShelfTabView(model: model, shelf: model.shelf)
        case .notifications: NotificationsTabView(service: model.notifications, settings: model.settings)
        case .mixer: MixerTabView(model: model, mixer: model.mixer)
        case .calendar: CalendarTabView(calendar: model.calendar, reminders: model.reminders)
        case .timer: TimerTabView(model: model, timer: model.timer, stopwatch: model.stopwatch, settings: model.settings)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(model.tabs.filter(NotchViewModel.Tab.leftTabs.contains)) { tab in
                    tabButton(tab)
                }
                if let level = model.level {
                    HStack(spacing: 6) {
                        Image(systemName: level.symbol).symbolSwap(level.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 20, alignment: .leading)
                            .accessibilityHidden(true)
                        // With two tabs on this side there is no room for the number.
                        LevelBar(level: level, showsPercent: !model.settings.fileShelf)
                    }
                    .frame(width: model.settings.fileShelf ? 66 : 104)
                    .padding(.leading, 6)
                    .transition(.opacity)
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
        // With Reduce Motion each capsule has its own id, so it fades instead of sliding.
        TabButton(symbol: tab.symbol, isSelected: model.tab == tab,
                  selectionID: reduceMotion ? tab.rawValue : "selection", namespace: tabSelection) {
            withAnimation(.notchTab) { model.tab = tab }
        }
        .accessibilityLabel(tab.title)
    }
}

private struct TabButton: View {
    let symbol: String
    let isSelected: Bool
    let selectionID: String
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .background {
                    if isSelected {
                        Capsule().fill(Color.white.opacity(0.18))
                            .matchedGeometryEffect(id: selectionID, in: namespace)
                    } else {
                        Capsule().fill(Color.white.opacity(isHovered ? 0.08 : 0))
                    }
                }
                .foregroundStyle(isSelected ? .white : .white.opacity(0.6))
        }
        .buttonStyle(PressButtonStyle(scale: 0.94))
        .onHover { isHovered = $0 }
    }
}
