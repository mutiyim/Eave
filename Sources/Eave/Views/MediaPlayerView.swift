import SwiftUI

struct MediaPlayerView: View {
    @ObservedObject var media: MediaService

    var body: some View {
        if let now = media.nowPlaying {
            HStack(spacing: 14) {
                Button(action: media.openPlayer) {
                    ArtworkView(image: media.artwork, size: 76, cornerRadius: 12)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(now.app.displayName)")

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(now.title.isEmpty ? String(localized: "Unknown") : now.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        platformLabel(now.app)
                    }
                    Text(now.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    ProgressRow(now: now, onSeek: media.seek(to:))
                    controls(now)
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.4))
                Text("Nothing playing")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text("Play something in any app to control it here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    private func platformLabel(_ app: PlayerApp) -> some View {
        HStack(spacing: 4) {
            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 14, height: 14)
            }
            Text(app.displayName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
        }
        .fixedSize()
    }

    private func controls(_ now: NowPlaying) -> some View {
        HStack(spacing: 22) {
            ControlButton(symbol: "backward.fill", size: 14, action: media.previousTrack)
                .dimmed(!now.canSkipPrevious)
            ControlButton(symbol: now.isPlaying ? "pause.fill" : "play.fill", size: 20, action: media.playPause)
                .dimmed(!now.canPlayPause)
            ControlButton(symbol: "forward.fill", size: 14, action: media.nextTrack)
                .dimmed(!now.canSkipNext)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Time labels plus a progress bar you can click or drag to seek.
private struct ProgressRow: View {
    let now: NowPlaying
    let onSeek: (TimeInterval) -> Void

    /// Set while the user is dragging; the bar follows the pointer instead of playback.
    @State private var scrubFraction: Double?
    @State private var isHovered = false

    private var canSeek: Bool { now.canSeek }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let livePosition = now.currentPosition(at: context.date)
            let fraction = scrubFraction ?? (canSeek ? livePosition / now.duration : 0)
            let shownPosition = scrubFraction.map { $0 * now.duration } ?? livePosition
            let isActive = canSeek && (isHovered || scrubFraction != nil)

            HStack(spacing: 8) {
                Text(shownPosition.clockString).frame(width: 34, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white.opacity(isActive ? 1 : 0.85))
                            .frame(width: geo.size.width * CGFloat(clamp(fraction)))
                    }
                    .frame(height: isActive ? 7 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(seekGesture(width: geo.size.width), including: canSeek ? .all : .none)
                }
                .frame(height: 14)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.15), value: isActive)
                Text(canSeek ? now.duration.clockString : "--:--").frame(width: 34, alignment: .leading)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(isActive ? 0.8 : 0.5))
        }
    }

    /// A click (zero-distance drag) jumps straight there; dragging scrubs and seeks on release.
    private func seekGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                scrubFraction = clamp(value.location.x / max(width, 1))
            }
            .onEnded { value in
                let target = clamp(value.location.x / max(width, 1))
                onSeek(target * now.duration)
                scrubFraction = nil
            }
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}

private extension View {
    /// A control the current source doesn't support.
    func dimmed(_ isDimmed: Bool) -> some View {
        disabled(isDimmed).opacity(isDimmed ? 0.3 : 1)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolSwap(symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size + 16, height: size + 12)
                .background(Circle().fill(Color.white.opacity(isHovered ? 0.12 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressButtonStyle(scale: 0.9))
        .onHover { isHovered = $0 }
    }
}
