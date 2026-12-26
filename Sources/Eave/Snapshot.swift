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
        // `-sideWidth 40` checks the narrowest island.
        let sideWidth = UserDefaults.standard.double(forKey: "sideWidth")
        if sideWidth > 0 { model.settings.compactSideWidth = sideWidth }
        let track = NowPlaying(app: .music, title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming",
                               isPlaying: true, duration: 243, position: 84, positionDate: Date(), artworkURL: nil)
        let artwork = sampleArtwork()
        model.media.setPreviewState(track, artwork: artwork)

        model.battery.setPreview(level: 82, isCharging: false)
        model.launchAtLogin.setPreview(isEnabled: true)

        let now = Date()
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        func icon(_ bundleID: String) -> NSImage? {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { flattened(NSWorkspace.shared.icon(forFile: $0.path)) }
        }

        PlayerApp.iconCache[PlayerApp.music.bundleID] = icon(PlayerApp.music.bundleID)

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
                     isPlaying: false, volume: 1.3, isMuted: true),
        ])

        let headphones = AudioDevice(id: 1, uid: "preview", name: "AirPods Pro", symbol: "airpodspro", isHeadphones: true)
        model.audioDevices.setPreview([headphones])

        // Compact live activities, in the island's priority order (lowest first).
        render(model, to: dir, name: "compact-media", compact: true)
        model.setPreviewTrackBanner(track)
        render(model, to: dir, name: "compact-track-change", compact: true)
        model.setPreviewTrackBanner(nil)
        model.calendar.setPreviewEvents(events)
        render(model, to: dir, name: "compact-event", compact: true)
        model.setEventBanner(events[0])
        render(model, to: dir, name: "compact-event-banner", compact: true)
        model.setEventBanner(nil)
        model.timer.start(minutes: 5)
        render(model, to: dir, name: "compact-timer", compact: true)
        model.notifications.setPreview(history: [message, mail], active: message)
        render(model, to: dir, name: "compact-notification", compact: true)

        let long = NotificationItem(appName: "Messages", bundleID: "com.apple.MobileSMS", icon: message.icon,
                                    title: "Deniz", body: "The table is at the back, next to the window. I'll be there ten minutes early, so just come in when you arrive.",
                                    date: now, element: nil)
        let short = NotificationItem(appName: "Messages", bundleID: "com.apple.MobileSMS", icon: message.icon,
                                     title: "Ada", body: "OK!", date: now, element: nil)
        for (item, name) in [(long, "compact-notification-long"), (short, "compact-notification-short")] {
            model.notifications.setPreview(history: [message, mail], active: item)
            render(model, to: dir, name: name, compact: true)
        }

        // Every tab of the open island.
        model.notifications.setPreview(history: [message, mail], active: nil)
        withTransaction(Transaction(animation: nil)) { model.isExpanded = true }
        for (tab, name) in [(NotchViewModel.Tab.home, "expanded-media"), (.notifications, "expanded-notifications"),
                            (.mixer, "expanded-mixer"), (.calendar, "expanded-calendar"),
                            (.timer, "expanded-timer")] {
            model.tab = tab
            render(model, to: dir, name: name)
        }
        let today = Calendar.current.startOfDay(for: now)
        let todo = [
            ReminderItem(id: "1", title: "Call the dentist", due: at(30), hasTime: true, list: "Personal", color: .systemBlue),
            ReminderItem(id: "2", title: "Water the plants", due: today, hasTime: false, list: "Home", color: .systemGreen),
            ReminderItem(id: "3", title: "Pay the electricity bill", due: today.addingTimeInterval(-86_400 / 2), hasTime: false,
                         list: "Home", color: .systemGreen),
        ]
        model.reminders.setPreview(todo, completing: ["2"])
        model.tab = .calendar
        render(model, to: dir, name: "expanded-calendar-reminders")
        model.calendar.setPreviewEvents([])
        render(model, to: dir, name: "expanded-reminders")
        model.calendar.setPreviewEvents(events)
        model.timer.stop()
        model.tab = .timer
        render(model, to: dir, name: "expanded-timer-idle")
        model.keepAwake.setPreview(.hour, until: at(60))
        model.stopwatch.start(at: at(-2.1))
        render(model, to: dir, name: "expanded-stopwatch")

        model.tab = .shelf
        render(model, to: dir, name: "expanded-shelf-empty")
        model.shelf.setPreview(["/Preview/Quarterly report.pdf", "/Preview/Holiday in Kas.jpg",
                                "/Preview/Meeting notes from the design review.txt", "/Preview/Archive.zip"])
        render(model, to: dir, name: "expanded-shelf")
        // A drag with nothing on it, from a private pasteboard: both drop targets.
        let drag = NSPasteboard.withUniqueName()
        model.beginFileDrag(drag)
        drag.releaseGlobally()
        model.dropTarget = .shelf
        render(model, to: dir, name: "expanded-shelf-drop")
        model.endFileDrag()

        // Battery alerts last: a transient outranks everything, so it stays out of the shots above.
        withTransaction(Transaction(animation: nil)) { model.isExpanded = false }
        model.calendar.setPreviewEvents([])
        model.stopwatch.pause()
        render(model, to: dir, name: "compact-stopwatch", compact: true)
        model.stopwatch.reset()
        model.media.setPreviewState(NowPlaying(app: .music, title: "", artist: "", album: "", isPlaying: false,
                                               duration: 0, position: 0, positionDate: now, artworkURL: nil), artwork: artwork)
        render(model, to: dir, name: "compact-awake", compact: true)
        model.media.setPreviewState(track, artwork: artwork)
        render(model, to: dir, name: "compact-media-awake", compact: true)
        model.keepAwake.setPreview(nil)
        model.show(.awakeEnded(isBatteryLow: false), for: 60)
        render(model, to: dir, name: "compact-awake-ended", compact: true)
        model.show(.updated(version: "1.0"), for: 60)
        render(model, to: dir, name: "compact-updated", compact: true)
        model.show(.charging(level: 82), for: 60)
        render(model, to: dir, name: "compact-charging", compact: true)
        model.show(.unplugged(level: 82), for: 60)
        render(model, to: dir, name: "compact-unplugged", compact: true)
        model.show(.lowBattery(level: 15), for: 60)
        render(model, to: dir, name: "compact-low-battery", compact: true)

        model.show(.headphones(headphones, battery: 80), for: 60)
        render(model, to: dir, name: "compact-headphones", compact: true)
        model.show(.headphonesLow(headphones, battery: 15), for: 60)
        render(model, to: dir, name: "compact-headphones-low", compact: true)
        model.show(.capsLock(isOn: true), for: 60)
        render(model, to: dir, name: "compact-caps-lock", compact: true)
        model.show(.downloads([URL(fileURLWithPath: "/Preview/Quarterly report.pdf")]), for: 60)
        render(model, to: dir, name: "compact-download", compact: true)
        model.show(.screenshots([URL(fileURLWithPath: "/Preview/Screenshot.png")]), for: 60)
        render(model, to: dir, name: "compact-screenshot", compact: true)
        model.show(.microphoneStaysOn, for: 60)
        render(model, to: dir, name: "compact-microphone-stays-on", compact: true)
        model.show(.microphone(isOn: false), for: 60)
        render(model, to: dir, name: "compact-microphone-off", compact: true)

        // A level outranks even those.
        model.showLevel(LevelReading(kind: .volume, value: 0.5), for: 60)
        render(model, to: dir, name: "compact-volume", compact: true)
        model.showLevel(LevelReading(kind: .volume, value: 0.5, isMuted: true), for: 60)
        render(model, to: dir, name: "compact-volume-muted", compact: true)
        model.showLevel(LevelReading(kind: .brightness, value: 1), for: 60)
        render(model, to: dir, name: "compact-brightness", compact: true)
        model.tab = .home
        withTransaction(Transaction(animation: nil)) { model.isExpanded = true }
        render(model, to: dir, name: "expanded-brightness")

        model.microphone.setPreview(isMuted: true)
        model.tab = .mixer
        render(model, to: dir, name: "expanded-mixer-microphone-off")
        model.settings.mutedApps = ["com.apple.mail": "Mail"]
        for pane in SettingsPane.allCases { renderForm(SettingsView(pane: pane, model: model), to: dir, name: "settings-\(pane.rawValue)") }
        withTransaction(Transaction(animation: nil)) { model.isExpanded = false }
        renderForm(WelcomeView(model: model, onDone: {}), to: dir, name: "welcome")
        renderForm(WelcomeView(model: model, page: .permissions, onDone: {}), to: dir, name: "welcome-permissions")

        print("Snapshots written to \(dir.path)")
        return true
    }

    private static func render(_ model: NotchViewModel, to dir: URL, name: String, compact: Bool = false) {
        // Compact shots are cropped to the top strip, where the island is.
        let size = CGSize(width: NotchViewModel.panelWidth,
                          height: compact ? model.shapeSize.height + 22 : NotchViewModel.expandedSize.height + 40)
        // Grey backdrop stands in for the desktop so the black island is visible.
        let view = NotchView(model: model)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.82))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cg = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    /// A grouped `Form` is AppKit-backed and renders blank through `ImageRenderer`, so draw it offscreen.
    private static func renderForm(_ view: some View, to dir: URL, name: String) {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    /// Redraws an app icon as a plain bitmap; the raw workspace icons dim the whole render.
    static func flattened(_ image: NSImage) -> NSImage {
        let size = NSSize(width: 128, height: 128)
        return NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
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
