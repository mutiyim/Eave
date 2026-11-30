import SwiftUI

struct TimerTabView: View {
    @ObservedObject var timer: TimerService

    private let presets: [Double] = [1, 5, 10, 25]

    var body: some View {
        if timer.isActive {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.15), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: timer.progress)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: timer.progress)
                }
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 10) {
                    Text(timer.remaining.clockString)
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.isRunning ? .white : .white.opacity(0.5))
                    HStack(spacing: 8) {
                        PillButton(title: timer.isRunning ? "Pause" : "Resume",
                                   symbol: timer.isRunning ? "pause.fill" : "play.fill",
                                   tint: .orange, action: timer.toggle)
                        PillButton(title: "+1 min", symbol: "plus", tint: .white) { timer.add(seconds: 60) }
                        PillButton(title: "Stop", symbol: "xmark", tint: .white, action: timer.stop)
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
                        PillButton(title: "\(Int(minutes)) min", symbol: nil, tint: .orange) {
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
                    Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(tint.opacity(isHovered ? 0.35 : 0.22)))
            .foregroundStyle(tint == .white ? Color.white : tint)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
