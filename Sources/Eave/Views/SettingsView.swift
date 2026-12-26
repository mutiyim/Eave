import SwiftUI

/// The tabs of the Settings window.
enum SettingsPane: String, CaseIterable {
    case general, island, features

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .island: return String(localized: "Island")
        case .features: return String(localized: "Features")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .island: return "macbook"
        case .features: return "square.grid.2x2"
        }
    }
}

/// Content of one pane of the Eave Settings window.
struct SettingsView: View {
    let pane: SettingsPane
    @ObservedObject var settings: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService
    @ObservedObject var notifications: NotificationService
    @ObservedObject var updates: UpdateChecker
    @ObservedObject var installer: UpdateInstaller
    @ObservedObject var fileAlerts: FileAlerts
    @ObservedObject var reminders: ReminderService

    @State private var multipleDisplays = NSScreen.screens.count > 1

    @MainActor
    init(pane: SettingsPane, model: NotchViewModel) {
        self.pane = pane
        settings = model.settings
        launchAtLogin = model.launchAtLogin
        notifications = model.notifications
        updates = model.updates
        installer = model.installer
        fileAlerts = model.fileAlerts
        reminders = model.reminders
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            switch pane {
            case .general: general
            case .island: island
            case .features: features
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: launchAtLogin.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            multipleDisplays = NSScreen.screens.count > 1
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // Only react to our own window, not other Eave panels.
            if (note.object as? NSWindow)?.identifier == SettingsWindowController.identifier {
                launchAtLogin.refresh()
                reminders.reload()
            }
        }
    }

    // MARK: - General

    @ViewBuilder
    private var general: some View {
        Section {
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ))
            if launchAtLogin.needsApproval {
                warning("Waiting for approval in System Settings", button: "Open", action: launchAtLogin.openLoginItemsSettings)
            }
            if let error = launchAtLogin.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }

        Section("Updates") {
            Toggle("Check for updates automatically", isOn: $settings.checkForUpdates)
                .onChange(of: settings.checkForUpdates) { updates.checkIfDue() }
            if settings.checkForUpdates {
                Toggle(isOn: $settings.installUpdates) {
                    Text("Install updates automatically")
                    Text("While you're away from the Mac, or when you quit Eave. Eave restarts by itself.")
                }
            }
            if let update = updates.available {
                HStack {
                    Text("Version \(update.version) is available")
                    Spacer()
                    if installer.canInstall {
                        Button("Install and Restart") {
                            Task {
                                if await installer.prepare(update) { installer.installAndRestart() } else { NSWorkspace.shared.open(update.url) }
                            }
                        }
                        .disabled(installer.isPreparing)
                    } else {
                        Button("Open Release Page") { NSWorkspace.shared.open(update.url) }
                    }
                }
            }
            HStack {
                if let status = updates.status {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Check for Updates…") { Task { await updates.check() } }
                    .disabled(updates.isChecking)
            }
        }

        Section {
            HStack {
                Text(verbatim: "Eave \(version)")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Eave") { NSApp.terminate(nil) }
            }
        }
    }

    // MARK: - Island

    @ViewBuilder
    private var island: some View {
        Section("Opening") {
            Picker("Open the island", selection: $settings.openMode) {
                Text("On hover").tag(OpenMode.hover)
                Text("On click").tag(OpenMode.click)
            }
            if settings.openMode == .hover {
                LabeledContent("Opening delay") {
                    slider(value: String(localized: "\(settings.openingDelay.formatted(.number.precision(.fractionLength(2)))) s")) {
                        Slider(value: $settings.openingDelay, in: SettingsStore.openingDelayRange)
                    }
                }
            }
            Toggle(isOn: $settings.keyboardShortcut) {
                Text("Keyboard shortcut ⌃⌥⌘E")
                Text("Arrow keys change tabs, Esc closes.")
            }
            Toggle(isOn: $settings.swipeGestures) {
                Text("Swipe gestures")
                Text("Two fingers over the island: sideways to skip songs or change tabs, down to open, up to close.")
            }
        }

        Section("Appearance") {
            LabeledContent {
                slider(value: String(localized: "\(Int(settings.compactSideWidth)) px")) {
                    // No `step:`, which would draw a tick for every pixel.
                    Slider(value: Binding(get: { settings.compactSideWidth },
                                          set: { settings.compactSideWidth = $0.rounded() }),
                           in: SettingsStore.widthRange)
                }
            } label: {
                Text("Live activity width")
                Text("The space beside the notch.")
            }
            if multipleDisplays {
                Picker("Show on", selection: $settings.displayMode) {
                    Text("Main display").tag(DisplayMode.main)
                    Text("Active display").tag(DisplayMode.active)
                }
            }
            Toggle("Hide in full screen", isOn: $settings.hideInFullScreen)
        }
    }

    // MARK: - Features

    @ViewBuilder
    private var features: some View {
        Section {
            Toggle(isOn: $settings.fileShelf) {
                Text("File shelf")
                Text("Drag files to the notch to keep them at hand or AirDrop them.")
            }
            if settings.fileShelf {
                Toggle(isOn: $settings.screenshotsToShelf) {
                    Text("Add new screenshots to the shelf")
                    Text("Keeps the last \(ShelfStore.screenshotLimit). The files stay where they are.")
                }
                if fileAlerts.screenshotsBlocked { folderWarning }
            }
            Toggle(isOn: $settings.showDownloads) {
                Text("Show finished downloads")
                if settings.fileShelf { Text("Open the island while the name is showing to put the file on the shelf.") }
            }
            if fileAlerts.downloadsBlocked { folderWarning }
        }

        Section {
            Toggle(isOn: $settings.showLevels) {
                Text("Show volume and brightness in the island")
                Text("Replaces the macOS overlay.")
            }
            Toggle("Show Caps Lock in the island", isOn: $settings.showCapsLock)
            if settings.showLevels || settings.showCapsLock, !notifications.isTrusted {
                warning("Needs the Accessibility permission", button: "Allow", action: notifications.requestAccess)
            }
            Toggle(isOn: $settings.showHeadphones) {
                Text("Show headphones when they connect")
                Text("Also when their battery gets low, if they report it.")
            }
            Toggle(isOn: $settings.microphoneShortcut) {
                Text("Microphone shortcut ⌃⌥⌘M")
                Text("Turns the microphone off and on for all apps. A red icon stays in the island while it is off.")
            }
        }

        Section {
            Toggle(isOn: $settings.showReminders) {
                Text("Show reminders in the Calendar tab")
                Text("Those due today and overdue. Click the circle to complete one.")
            }
            .onChange(of: settings.showReminders) { if settings.showReminders { reminders.requestAccess() } }
            if settings.showReminders, reminders.access == .denied {
                warning("Reminders access is turned off", button: "Open Settings", action: reminders.openPrivacySettings)
            }
        }

        Section {
            if settings.mutedApps.isEmpty {
                Text("No muted apps")
                    .foregroundStyle(.secondary)
            }
            ForEach(settings.mutedApps.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }, id: \.key) { app in
                LabeledContent(app.value) {
                    Button("Unmute") { settings.mutedApps[app.key] = nil }
                }
            }
        } header: {
            Text("Muted notifications")
        } footer: {
            Text("To mute an app, hover over its notification in the island and click the crossed-out bell.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Rows

    private func slider(value: String, @ViewBuilder _ slider: () -> some View) -> some View {
        HStack {
            slider()
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .frame(width: 210)
    }

    private var folderWarning: some View {
        warning("macOS doesn't let Eave see the folder", button: "Open Settings") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func warning(_ text: LocalizedStringKey, button: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        HStack {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            Spacer()
            Button(button, action: action)
        }
    }
}
