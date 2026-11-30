import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = NotchViewModel()
    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController(model: model)
        controller.show()
        notchController = controller

        setupStatusItem()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Give every app its normal audio back immediately.
        model.mixer.tearDown()
    }

    @objc private func screenParametersChanged() {
        notchController?.reposition()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "drop.fill", accessibilityDescription: "Eave")

        let menu = NSMenu()
        let about = NSMenuItem(title: "Eave \(Self.version)", action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        menu.addItem(.separator())
        let dump = NSMenuItem(title: "Save Notification Debug Dump", action: #selector(saveNotificationDump), keyEquivalent: "")
        dump.target = self
        menu.addItem(dump)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Eave", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func saveNotificationDump() {
        model.notifications.saveDebugDump()
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
