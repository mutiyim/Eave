import AppKit
import SwiftUI

/// The regular Settings window, with one toolbar tab per pane. Created on first
/// use and reused afterwards.
@MainActor
final class SettingsWindowController {
    /// The window's title is the open pane's, so the window is recognized by this.
    static let identifier = NSUserInterfaceItemIdentifier("EaveSettings")

    private let model: NotchViewModel
    private var window: NSWindow?

    init(model: NotchViewModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let tabs = SettingsTabController()
            tabs.tabStyle = .toolbar
            for pane in SettingsPane.allCases {
                let hosting = NSHostingController(rootView: SettingsView(pane: pane, model: model))
                // The window follows the content height as rows come and go.
                hosting.sizingOptions = [.preferredContentSize]
                hosting.title = pane.title
                let item = NSTabViewItem(viewController: hosting)
                item.label = pane.title
                item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
                tabs.addTabViewItem(item)
            }
            let window = NSWindow(contentViewController: tabs)
            window.identifier = Self.identifier
            window.styleMask = [.titled, .closable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            tabs.fitWindow()
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Sizes the window to the open pane, keeping its top edge in place.
private final class SettingsTabController: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindow()
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        fitWindow()
    }

    func fitWindow() {
        guard let window = view.window, tabViewItems.indices.contains(selectedTabViewItemIndex),
              let pane = tabViewItems[selectedTabViewItemIndex].viewController else { return }
        window.title = pane.title ?? ""
        let size = pane.view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }
}
