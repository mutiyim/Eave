import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = NotchViewModel()
    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var updateItem: NSMenuItem?
    private var settingsWindow: SettingsWindowController?
    private var welcomeWindow: WelcomeWindowController?
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController(model: model)
        controller.show()
        notchController = controller

        settingsWindow = SettingsWindowController(model: model)
        welcomeWindow = WelcomeWindowController(model: model)

        setupStatusItem()
        quitOnTerminationSignal()
        model.startLevelKeys()
        model.startAlerts()
        model.startUpdates()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        if model.launchAtLogin.isFirstLaunch { openGuide() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Give every app its normal audio back immediately.
        model.mixer.tearDown()
        model.microphone.tearDown()
        model.reminders.tearDown()
        model.media.tearDown()
        model.installer.installOnQuit()
    }

    /// `pkill` and `kill` quit like the menu item does, so `applicationWillTerminate` runs.
    private func quitOnTerminationSignal() {
        // An empty handler, not SIG_IGN: child processes inherit SIG_IGN and then can't be terminated.
        signal(SIGTERM) { _ in }
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSignal = source
    }

    @objc private func screenParametersChanged() {
        notchController?.reposition()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "drop.fill", accessibilityDescription: "Eave")

        let menu = NSMenu()
        menu.delegate = self
        let about = NSMenuItem(title: "Eave \(Self.version)", action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        let update = NSMenuItem(title: "", action: #selector(openUpdate), keyEquivalent: "")
        update.target = self
        update.isHidden = true
        menu.addItem(update)
        updateItem = update
        menu.addItem(.separator())
        let settings = NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let guide = NSMenuItem(title: String(localized: "Eave Guide"), action: #selector(openGuide), keyEquivalent: "")
        guide.target = self
        menu.addItem(guide)
        let check = NSMenuItem(title: String(localized: "Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        menu.addItem(check)
        let dump = NSMenuItem(title: String(localized: "Save Notification Debug Dump"), action: #selector(saveNotificationDump), keyEquivalent: "")
        dump.target = self
        menu.addItem(dump)
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Eave"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let update = model.updates.available
        updateItem?.isHidden = update == nil
        if let update { updateItem?.title = String(localized: "Version \(update.version) is available") }
    }

    /// Installs the update, or opens its page if this copy can't replace itself.
    @objc private func openUpdate() {
        guard let update = model.updates.available else { return }
        Task {
            if await model.installer.prepare(update) {
                model.installer.installAndRestart()
            } else if !model.installer.isPreparing {
                NSWorkspace.shared.open(update.url)
            }
        }
    }

    /// A menu has no room for a result, so a check started there answers in an alert.
    @objc private func checkForUpdates() {
        Task {
            await model.updates.check()
            scheduleUpdateResult()
        }
    }

    /// Outside the main queue: a modal alert started from it would hold up
    /// everything queued there, and the island would freeze meanwhile.
    private func scheduleUpdateResult() {
        RunLoop.main.perform {
            MainActor.assumeIsolated { [weak self] in self?.showUpdateResult() }
        }
    }

    private func showUpdateResult() {
        let alert = NSAlert()
        alert.messageText = model.updates.status ?? ""
        let hasUpdate = model.updates.available != nil
        if hasUpdate {
            alert.addButton(withTitle: model.installer.canInstall ? String(localized: "Install and Restart") : String(localized: "Open Release Page"))
            alert.addButton(withTitle: String(localized: "Later"))
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, hasUpdate { openUpdate() }
    }

    @objc private func openSettings() {
        settingsWindow?.show()
    }

    @objc private func openGuide() {
        welcomeWindow?.show()
    }

    @objc private func saveNotificationDump() {
        model.notifications.saveDebugDump()
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
