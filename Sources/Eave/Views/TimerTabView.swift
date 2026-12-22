import SwiftUI

struct TimerTabView: View {
    @ObservedObject var timer: TimerService

    private let presets: [Double] = [1, 5, 10, 25]

    var body: some View {
        if timer.isActive {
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
            }
        } else {
            VStack(spacing: 12) {
                Text("Start a timer")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 10) {
                    ForEach(presets, id: \.self) { minutes in
                        PillButton(title: String(localized: "\(Int(minutes)) min"), symbol: nil, tint: .orange) {
                            timer.start(minutes: minutes)
                        }
                    }
                }
            }
        }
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
