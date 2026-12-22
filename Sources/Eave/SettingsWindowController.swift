import AppKit
import SwiftUI

/// The regular Settings window. Created on first use and reused afterwards.
@MainActor
final class SettingsWindowController {
    static let title = String(localized: "Eave Settings")

    private let model: NotchViewModel
    private var window: NSWindow?

    init(model: NotchViewModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(
                rootView: SettingsView(settings: model.settings, launchAtLogin: model.launchAtLogin,
                                       notifications: model.notifications, updates: model.updates)
            )
            // The window follows the content height as rows come and go.
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: hosting)
            window.title = Self.title
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
