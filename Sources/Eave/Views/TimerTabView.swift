import SwiftUI

struct TimerTabView: View {
    let model: NotchViewModel
    @ObservedObject var timer: TimerService
    @ObservedObject var stopwatch: Stopwatch
    @ObservedObject var settings: SettingsStore

    private let presets: [Double] = [1, 5, 10, 25]

    var body: some View {
        if stopwatch.isActive {
            stopwatchView
        } else if timer.isActive {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.15), lineWidth: 5)
                    // Redrawn from the end date; TimerService only publishes once a second.
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !timer.isRunning)) { context in
                        Circle()
                            .trim(from: 0, to: timer.progress(at: context.date))
                            .stroke(Color.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 10) {
                    Text(timer.remaining.clockString)
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .countdownDigits(timer.remaining.clockString)
                        .foregroundStyle(timer.isRunning ? .white : .white.opacity(0.5))
                    HStack(spacing: 8) {
                        PillButton(title: timer.isRunning ? String(localized: "Pause") : String(localized: "Resume"),
                                   symbol: timer.isRunning ? "pause.fill" : "play.fill",
                                   tint: .orange, action: timer.toggle)
                        PillButton(title: String(localized: "+1 min"), symbol: nil, tint: .white) { timer.add(seconds: 60) }
                        PillButton(title: String(localized: "Stop"), symbol: "xmark", tint: .white, action: timer.stop)
                    }
                }
                Spacer(minLength: 0)
                KeepAwakeChip(model: model, keepAwake: model.keepAwake)
            }
        } else {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(presets, id: \.self) { minutes in
                        PillButton(title: String(localized: "\(Int(minutes)) min"), symbol: nil, tint: .orange) {
                            timer.start(minutes: minutes)
                        }
                    }
                }
                customLength
                HStack(spacing: 10) {
                    Chip(symbol: "stopwatch", title: String(localized: "Stopwatch"), tint: .white, showsChevron: false) { stopwatch.start() }
                    KeepAwakeChip(model: model, keepAwake: model.keepAwake)
                }
            }
        }
    }

    private var stopwatchView: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                // Tenths come from the clock; Stopwatch only publishes once a second.
                TimelineView(.animation(minimumInterval: 0.1, paused: !stopwatch.isRunning)) { context in
                    let elapsed = stopwatch.elapsed(at: context.date)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(elapsed.rounded(.down).clockString)
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                        Text(verbatim: (Locale.current.decimalSeparator ?? ".") + "\(Int(elapsed * 10) % 10)")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .monospacedDigit()
                }
                .foregroundStyle(stopwatch.isRunning ? .white : .white.opacity(0.5))
                HStack(spacing: 8) {
                    PillButton(title: stopwatch.isRunning ? String(localized: "Pause") : String(localized: "Resume"),
                               symbol: stopwatch.isRunning ? "pause.fill" : "play.fill",
                               tint: .orange) { stopwatch.toggle() }
                    PillButton(title: String(localized: "Reset"), symbol: "xmark", tint: .white, action: stopwatch.reset)
                }
            }
            Spacer(minLength: 0)
            KeepAwakeChip(model: model, keepAwake: model.keepAwake)
        }
    }

    private var customLength: some View {
        HStack(spacing: 6) {
            stepButton("minus", label: String(localized: "Shorter"), to: TimerLength.shorter(than: settings.customTimerMinutes))
            Text("\(settings.customTimerMinutes) min")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 64)
            stepButton("plus", label: String(localized: "Longer"), to: TimerLength.longer(than: settings.customTimerMinutes))
            PillButton(title: String(localized: "Start"), symbol: "play.fill", tint: .orange) {
                timer.start(minutes: Double(settings.customTimerMinutes))
            }
            .padding(.leading, 6)
        }
    }

    /// Holding the button keeps stepping.
    private func stepButton(_ symbol: String, label: String, to minutes: Int) -> some View {
        Button { settings.customTimerMinutes = minutes } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.15)))
        }
        .buttonStyle(PressButtonStyle(scale: 0.92))
        .buttonRepeatBehavior(.enabled)
        .disabled(minutes == settings.customTimerMinutes)
        .accessibilityLabel(label)
    }
}

struct PillButton: View {
    let title: String
    let symbol: String?
    let tint: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).symbolSwap(symbol).font(.system(size: 10, weight: .bold))
                }
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(tint.opacity(isHovered ? 0.35 : 0.22)))
            .foregroundStyle(tint == .white ? Color.white : tint)
        }
        .buttonStyle(PressButtonStyle(scale: 0.96))
        .onHover { isHovered = $0 }
    }
}

/// Stops the Mac from sleeping, for a while or until switched off.
private struct KeepAwakeChip: View {
    let model: NotchViewModel
    @ObservedObject var keepAwake: KeepAwake

    private var title: String {
        guard keepAwake.isOn else { return String(localized: "Keep awake") }
        guard let end = keepAwake.endDate else { return String(localized: "Awake") }
        return String(localized: "Awake until \(end.formatted(date: .omitted, time: .shortened))")
    }

    var body: some View {
        Chip(symbol: keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", title: title,
             tint: keepAwake.isOn ? .yellow : .white, showsChevron: true, action: choose)
    }

    private func choose() {
        let menu = NSMenu()
        func add(_ title: String, _ length: KeepAwake.Length?) {
            let item = ActionMenuItem(title: title) { [keepAwake] in
                if let length { keepAwake.start(length) } else { keepAwake.stop() }
            }
            item.state = keepAwake.length == length ? .on : .off
            menu.addItem(item)
        }
        add(String(localized: "Off"), nil)
        add(String(localized: "For 1 hour"), .hour)
        add(String(localized: "For 2 hours"), .twoHours)
        add(String(localized: "Until I turn it off"), .endless)
        menu.popUp(from: model)
    }
}
