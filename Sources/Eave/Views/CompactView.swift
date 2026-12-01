import AppKit
import QuartzCore
import SwiftUI

/// The "live activity" look: content on both sides of the hardware notch.
struct CompactView: View {
    @ObservedObject var model: NotchViewModel
    let activity: CompactActivity

    var body: some View {
        // One structure for every activity, so the strip (and its equalizer
        // NSView) keeps its identity when the track banner comes and goes.
        VStack(spacing: 0) {
            strip
                .frame(height: model.notchSize.height)
            if case .trackChange(let banner) = activity {
                bannerRow(banner)
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
    }

    /// Title and artist below the strip, centered on the island. Reads the live
    /// track when it still matches, so late metadata shows up in place.
    private func bannerRow(_ banner: NowPlaying) -> some View {
        let live = model.media.nowPlaying.flatMap { $0.trackKey == banner.trackKey ? $0 : nil } ?? banner
        return VStack(alignment: .center, spacing: 1) {
            Text(live.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1).truncationMode(.tail)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Text(live.artist)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1).truncationMode(.tail)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, NotchViewModel.collapsedTopRadius + 10)
        .frame(maxHeight: .infinity)
    }

    private var strip: some View {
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
    }

    @ViewBuilder
    private var leading: some View {
        switch activity {
        case .transient(.charging):
            Image(systemName: "bolt.fill").foregroundStyle(.green)
        case .transient(.unplugged):
            Image(systemName: "bolt.slash.fill").foregroundStyle(.white.opacity(0.7))
        case .transient(.lowBattery):
            Image(systemName: "battery.25percent").foregroundStyle(.red)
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
        case .media, .widthPreview, .trackChange:
            ArtworkView(image: model.media.artwork, size: 22, cornerRadius: 5)
        }
    }

    private var isWidthPreview: Bool {
        if case .widthPreview = activity { return true }
        return false
    }

    @ViewBuilder
    private var trailing: some View {
        switch activity {
        case .transient(.charging(let level)):
            Text("\(level)%").foregroundStyle(.green)
        case .transient(.unplugged(let level)):
            Text("\(level)%").foregroundStyle(.white.opacity(0.7))
        case .transient(.lowBattery(let level)):
            Text("\(level)%").foregroundStyle(.red)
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
        case .media, .trackChange, .widthPreview:
            // The preview keeps animating even when nothing is playing.
            AudioBars(isPlaying: model.media.nowPlaying?.isPlaying ?? isWidthPreview, colors: model.media.artworkColors)
                .frame(width: 20, height: 14)
        }
    }
}

/// Small animated equalizer shown while music plays.
struct AudioBars: View {
    let isPlaying: Bool
    let colors: [NSColor]

    var body: some View {
        if Snapshot.isRendering {
            // ImageRenderer can't draw AppKit views; use a still frame.
            HStack(spacing: 2) {
                ForEach(Array([0.5, 0.9, 0.4, 0.75].enumerated()), id: \.offset) { index, height in
                    Capsule().fill(Color(nsColor: EqualizerView.barColor(at: index, in: colors)))
                        .frame(width: 3).scaleEffect(x: 1, y: height)
                }
            }
        } else {
            EqualizerBars(isPlaying: isPlaying, colors: colors)
        }
    }
}

/// The equalizer animation runs as Core Animation in the window server, so it
/// costs the app almost no CPU (a SwiftUI timeline would redraw every frame).
private struct EqualizerBars: NSViewRepresentable {
    let isPlaying: Bool
    let colors: [NSColor]

    func makeNSView(context: Context) -> EqualizerView { EqualizerView(initialColors: colors) }
    func updateNSView(_ view: EqualizerView, context: Context) {
        view.setColors(colors)
        view.setPlaying(isPlaying)
    }
}

fileprivate final class EqualizerView: NSView {
    private let bars: [CALayer] = (0..<4).map { _ in CALayer() }
    private var playing: Bool?
    private var colors: [NSColor] = []
    private static let frameRate = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)

    /// Bar `index` takes `colors[index % count]`; white when there are none.
    static func barColor(at index: Int, in colors: [NSColor]) -> NSColor {
        colors.isEmpty ? NSColor.white.withAlphaComponent(0.9) : colors[index % colors.count]
    }

    /// Starts in `initialColors` with no fade, so a new view never flashes white.
    init(initialColors: [NSColor]) {
        colors = initialColors
        super.init(frame: .zero)
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = Self.barColor(at: index, in: initialColors).cgColor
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

    func setColors(_ newColors: [NSColor]) {
        guard newColors != colors else { return }
        colors = newColors
        for (index, bar) in bars.enumerated() {
            let animation = CABasicAnimation(keyPath: "backgroundColor")
            animation.fromValue = bar.presentation()?.backgroundColor ?? bar.backgroundColor
            animation.duration = 0.4
            animation.preferredFrameRateRange = Self.frameRate
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.backgroundColor = Self.barColor(at: index, in: newColors).cgColor
            CATransaction.commit()
            bar.add(animation, forKey: "color")
        }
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
                animation.preferredFrameRateRange = Self.frameRate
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
