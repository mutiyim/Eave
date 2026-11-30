import AppKit
import QuartzCore
import SwiftUI

/// The "live activity" look: content on both sides of the hardware notch.
struct CompactView: View {
    @ObservedObject var model: NotchViewModel
    let activity: CompactActivity

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: model.compactSideWidth, alignment: .leading)
                .padding(.leading, 10)
            Spacer(minLength: model.notchSize.width - 20)
            trailing
                .frame(width: model.compactSideWidth, alignment: .trailing)
                .padding(.trailing, 10)
        }
        .padding(.horizontal, NotchViewModel.collapsedTopRadius)
        .frame(height: model.notchSize.height)
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var leading: some View {
        switch activity {
        case .transient(.charging):
            Image(systemName: "bolt.fill").foregroundStyle(.green)
        case .transient(.timerFinished):
            Image(systemName: "bell.fill").foregroundStyle(.orange)
        case .notification(let item):
            HStack(spacing: 6) {
                AppIconView(icon: item.icon, size: 20)
                Text(item.title).lineLimit(1)
            }
        case .timer:
            Image(systemName: "timer").foregroundStyle(.orange)
        case .event(let event):
            Image(systemName: "calendar").foregroundStyle(Color(nsColor: event.color))
        case .media:
            ArtworkView(image: model.media.artwork, size: 22, cornerRadius: 5)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch activity {
        case .transient(.charging(let level)):
            Text("\(level)%").foregroundStyle(.green)
        case .transient(.timerFinished):
            Text("Done").foregroundStyle(.orange)
        case .notification(let item):
            Text(item.body.isEmpty ? (item.appName ?? "") : item.body)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
        case .timer:
            Text(model.timer.remaining.clockString)
                .monospacedDigit()
                .foregroundStyle(.orange)
        case .event(let event):
            Text(event.relativeLabel())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Color(nsColor: event.color))
        case .media:
            AudioBars(isPlaying: model.media.nowPlaying?.isPlaying ?? false)
                .frame(width: 20, height: 14)
        }
    }
}

/// Small animated equalizer shown while music plays.
struct AudioBars: View {
    let isPlaying: Bool

    var body: some View {
        if Snapshot.isRendering {
            // ImageRenderer can't draw AppKit views; use a still frame.
            HStack(spacing: 2) {
                ForEach([0.5, 0.9, 0.4, 0.75], id: \.self) { height in
                    Capsule().fill(Color.white.opacity(0.9)).frame(width: 3).scaleEffect(x: 1, y: height)
                }
            }
        } else {
            EqualizerBars(isPlaying: isPlaying)
        }
    }
}

/// The equalizer animation runs as Core Animation in the window server, so it
/// costs the app almost no CPU (a SwiftUI timeline would redraw every frame).
private struct EqualizerBars: NSViewRepresentable {
    let isPlaying: Bool

    func makeNSView(context: Context) -> EqualizerView { EqualizerView() }
    func updateNSView(_ view: EqualizerView, context: Context) { view.setPlaying(isPlaying) }
}

private final class EqualizerView: NSView {
    private let bars: [CALayer] = (0..<4).map { _ in CALayer() }
    private var playing: Bool?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.withAlphaComponent(0.9).cgColor
            bar.cornerRadius = 1.5
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width: CGFloat = 3, gap: CGFloat = 2
        var x = (bounds.width - (4 * width + 3 * gap)) / 2
        for bar in bars {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: x + width / 2, y: bounds.midY)
            x += width + gap
        }
        CATransaction.commit()
    }

    func setPlaying(_ isPlaying: Bool) {
        guard isPlaying != playing else { return }
        playing = isPlaying
        let now = CACurrentMediaTime()
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "eq")
            if isPlaying {
                let animation = CABasicAnimation(keyPath: "transform.scale.y")
                animation.fromValue = 0.3
                animation.toValue = 1.0
                animation.duration = 0.32 + Double(index) * 0.09
                animation.autoreverses = true
                animation.repeatCount = .infinity
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                animation.beginTime = now - Double(index) * 0.17
                bar.add(animation, forKey: "eq")
                bar.transform = CATransform3DIdentity
            } else {
                bar.transform = CATransform3DMakeScale(1, 0.25, 1)
            }
        }
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.gray.opacity(0.5), .gray.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.45, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// An app's icon, or a bell when the sender is unknown.
struct AppIconView: View {
    let icon: NSImage?
    let size: CGFloat

    var body: some View {
        if let icon {
            Image(nsImage: icon).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: size * 0.6, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.25).fill(Color.white.opacity(0.15)))
        }
    }
}
