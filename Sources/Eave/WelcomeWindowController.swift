import AppKit
import SwiftUI

/// The first-launch guide. Built for each showing and thrown away on close, so
/// nothing of it runs in the background.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private let model: NotchViewModel
    private var window: NSWindow?

    init(model: NotchViewModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: WelcomeView(model: model) { [weak self] in self?.window?.close() })
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.title = String(localized: "Welcome to Eave")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(hosting.view.fittingSize)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
