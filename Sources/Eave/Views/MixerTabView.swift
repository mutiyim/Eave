import SwiftUI

struct MixerTabView: View {
    let model: NotchViewModel
    @ObservedObject var mixer: MixerService

    var body: some View {
        VStack(spacing: 6) {
            DeviceRow(model: model, devices: model.audioDevices, microphone: model.microphone)
            if mixer.permission == .denied {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text("Allow System Audio Recording to change app volumes.")
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    PillButton(title: String(localized: "Settings"), symbol: nil, tint: .yellow, action: mixer.openPermissionSettings)
                }
                .font(.system(size: 11, weight: .medium))
            } else if let error = mixer.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red.opacity(0.8))
                    .lineLimit(1)
            }

            if mixer.apps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "speaker.slash")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("No apps are playing sound")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxHeight: .infinity)
            } else {
                let rows = VStack(spacing: 4) {
                    ForEach(mixer.apps) { app in
                        MixerRow(app: app, mixer: mixer)
                    }
                }
                ViewThatFits(in: .vertical) {
                    rows.frame(maxHeight: .infinity, alignment: .top)
                    ScrollView(.vertical, showsIndicators: false) { rows }
                }
            }
        }
    }
}

/// Where all sound goes, and the microphone switch.
private struct DeviceRow: View {
    let model: NotchViewModel
    @ObservedObject var devices: AudioDevices
    @ObservedObject var microphone: MicrophoneService

    var body: some View {
        HStack(spacing: 8) {
            Chip(symbol: devices.current?.symbol ?? "speaker.slash.fill", title: devices.current?.name ?? String(localized: "Sound output"),
                 tint: .white, showsChevron: true, action: chooseOutput)
                .accessibilityLabel(String(localized: "Sound output"))
                .accessibilityValue(devices.current?.name ?? "")
            Spacer(minLength: 0)
            Chip(symbol: microphone.isMuted ? "mic.slash.fill" : "mic.fill",
                 title: microphone.isMuted ? String(localized: "Microphone off") : String(localized: "Microphone on"),
                 tint: microphone.isMuted ? .red : .white, showsChevron: false, action: model.toggleMicrophone)
        }
    }

    private func chooseOutput() {
        let menu = NSMenu()
        for device in devices.outputs {
            let item = ActionMenuItem(title: device.name) { devices.select(device) }
            item.image = NSImage(systemSymbolName: device.symbol, accessibilityDescription: nil)
            item.state = device.id == devices.currentID ? .on : .off
            menu.addItem(item)
        }
        let location = NSEvent.mouseLocation
        // Outside the button's own event: the menu runs until it is closed, and the
        // island must stay open for as long, with the pointer over the menu.
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                model.isMenuOpen = true
                menu.popUp(positioning: nil, at: NSPoint(x: location.x - 20, y: location.y - 12), in: nil)
                model.isMenuOpen = false
            }
        }
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(chosen), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func chosen() { run() }
}

private struct Chip: View {
    let symbol: String
    let title: String
    let tint: Color
    let showsChevron: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).symbolSwap(symbol)
                Text(title).lineLimit(1).truncationMode(.middle)
                if showsChevron {
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.6)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(Capsule().fill(tint.opacity(isHovered ? 0.24 : 0.14)))
            .foregroundStyle(tint)
        }
        .buttonStyle(PressButtonStyle(scale: 0.96))
        .onHover { isHovered = $0 }
    }
}

private struct MixerRow: View {
    let app: MixerApp
    let mixer: MixerService

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(icon: app.icon, size: 22)
                .opacity(app.isPlaying ? 1 : 0.5)
            Text(app.name)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .frame(width: 96, alignment: .leading)
                .foregroundStyle(.white.opacity(app.isPlaying ? 1 : 0.6))

            Button { mixer.toggleMute(app.bundleID) } label: {
                Image(systemName: app.isMuted ? "speaker.slash.fill" : speakerSymbol)
                    .symbolSwap(app.isMuted ? "speaker.slash.fill" : speakerSymbol)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .foregroundStyle(app.isMuted ? .red : .white.opacity(0.8))
            }
            .buttonStyle(.plain)

            VolumeSlider(value: app.volume, isMuted: app.isMuted) { mixer.setVolume($0, for: app.bundleID) }

            Text(app.isMuted ? String(localized: "Muted") : String(localized: "\(Int((app.volume * 100).rounded()))%"))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(app.volume > 1 && !app.isMuted ? .orange : .white.opacity(0.6))
                .frame(width: 40, alignment: .trailing)
                .onTapGesture(count: 2) { mixer.reset(app.bundleID) }
                .accessibilityHint(String(localized: "Double-click to reset to \(100)%"))
        }
        .frame(height: 26)
    }

    private var speakerSymbol: String {
        switch app.volume {
        case 0: return "speaker.fill"
        case ..<0.5: return "speaker.wave.1.fill"
        case ..<1.01: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

/// Thin slider from 0 to 150% with a tick at 100%. Click or drag to set.
private struct VolumeSlider: View {
    let value: Float
    let isMuted: Bool
    let onChange: (Float) -> Void
    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = CGFloat(value / MixerService.maxVolume)
            let unity = width / CGFloat(MixerService.maxVolume)
            let active = isHovered || isDragging

            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(isMuted ? Color.white.opacity(0.3) : (value > 1 ? Color.orange : Color.white))
                    .frame(width: max(0, width * fraction))
                Rectangle()
                    .fill(Color.white.opacity(0.5))
                    .frame(width: 1.5, height: active ? 12 : 8)
                    .offset(x: unity - 0.75)
            }
            .frame(height: active ? 7 : 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        onChange(Float(min(max(drag.location.x / max(width, 1), 0), 1)) * MixerService.maxVolume)
                    }
                    .onEnded { _ in isDragging = false }
            )
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: active)
        }
        .frame(height: 20)
    }
}
