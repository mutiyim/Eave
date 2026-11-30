import AppKit
import SwiftUI

/// `Eave --snapshot <dir>` renders each island state to a PNG and exits.
/// Handy for checking layout without hovering, and for README screenshots.
@MainActor
enum Snapshot {
    /// True while rendering PNGs, so views can swap AppKit-backed parts for still ones.
    static private(set) var isRendering = false

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot") else { return false }
        isRendering = true
        let dir = URL(fileURLWithPath: index + 1 < args.count ? args[index + 1] : "snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let model = NotchViewModel()
        if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main {
            model.updateNotchSize(NotchWindowController.notchSize(of: screen))
        }
        model.media.setPreviewState(
            NowPlaying(app: .music, title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming",
                       isPlaying: true, duration: 243, position: 84, positionDate: Date(), artworkURL: nil),
            artwork: sampleArtwork()
        )

        model.battery.setPreview(level: 82, isCharging: false)
        model.launchAtLogin.setPreview(isEnabled: true)

        let now = Date()
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        func icon(_ bundleID: String) -> NSImage? {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        }

        let message = NotificationItem(appName: "Messages", bundleID: "com.apple.MobileSMS", icon: icon("com.apple.MobileSMS"),
                                       title: "Deniz", body: "Are we still on for lunch? I booked a table at 1",
                                       date: now.addingTimeInterval(-20), element: nil)
        let mail = NotificationItem(appName: "Mail", bundleID: "com.apple.mail", icon: icon("com.apple.mail"),
                                    title: "GitHub", body: "[eave] New star on your repository",
                                    date: now.addingTimeInterval(-600), element: nil)
        let events = [
            CalendarEvent(id: "1", title: "Design review", start: at(4), end: at(34), isAllDay: false,
                          color: .systemOrange, location: nil,
                          joinURL: URL(string: "https://meet.google.com/abc-defg-hij")),
            CalendarEvent(id: "2", title: "Lunch with Deniz", start: at(95), end: at(155), isAllDay: false,
                          color: .systemGreen, location: "Karaköy", joinURL: nil),
            CalendarEvent(id: "3", title: "Gym", start: at(60 * 20), end: at(60 * 21), isAllDay: false,
                          color: .systemPurple, location: nil, joinURL: nil),
        ]
        model.mixer.setPreview([
            MixerApp(bundleID: "com.apple.Music", name: "Music", icon: icon("com.apple.Music"),
                     isPlaying: true, volume: 1, isMuted: false),
            MixerApp(bundleID: "com.apple.Safari", name: "Safari", icon: icon("com.apple.Safari"),
                     isPlaying: true, volume: 0.35, isMuted: false),
            MixerApp(bundleID: "com.hnc.Discord", name: "Discord", icon: icon("com.hnc.Discord"),
                     isPlaying: true, volume: 1.3, isMuted: false),
            MixerApp(bundleID: "com.apple.FaceTime", name: "FaceTime", icon: icon("com.apple.FaceTime"),
                     isPlaying: false, volume: 1, isMuted: true),
        ])

        // Compact live activities, in the island's priority order (lowest first).
        render(model, to: dir, name: "compact-media", compact: true)
        model.calendar.setPreviewEvents(events)
        render(model, to: dir, name: "compact-event", compact: true)
        model.timer.start(minutes: 5)
        render(model, to: dir, name: "compact-timer", compact: true)
        model.notifications.setPreview(history: [message, mail], active: message)
        render(model, to: dir, name: "compact-notification", compact: true)
        model.show(.charging(level: 82), for: 60)
        render(model, to: dir, name: "compact-charging", compact: true)

        // Every tab of the open island.
        model.notifications.setPreview(history: [message, mail], active: nil)
        model.isExpanded = true
        for (tab, name) in [(NotchViewModel.Tab.home, "expanded-media"), (.notifications, "expanded-notifications"),
                            (.mixer, "expanded-mixer"), (.calendar, "expanded-calendar"),
                            (.timer, "expanded-timer"), (.settings, "expanded-settings")] {
            model.tab = tab
            render(model, to: dir, name: name)
        }
        model.timer.stop()
        model.tab = .timer
        render(model, to: dir, name: "expanded-timer-idle")

        print("Snapshots written to \(dir.path)")
        return true
    }

    private static func render(_ model: NotchViewModel, to dir: URL, name: String, compact: Bool = false) {
        // Compact shots are cropped to the top strip, where the island is.
        let size = CGSize(width: NotchViewModel.expandedSize.width + 80,
                          height: compact ? model.notchSize.height + 22 : NotchViewModel.expandedSize.height + 40)
        // Grey backdrop stands in for the desktop so the black island is visible.
        let view = NotchView(model: model)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.82))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private static func sampleArtwork() -> NSImage {
        let size = NSSize(width: 200, height: 200)
        return NSImage(size: size, flipped: false) { rect in
            let gradient = NSGradient(colors: [.systemPurple, .systemPink, .systemOrange])
            gradient?.draw(in: rect, angle: 45)
            return true
        }
    }
}
