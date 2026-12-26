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

    @State private var multipleDisplays = NSScreen.screens.count > 1

    @MainActor
    init(pane: SettingsPane, model: NotchViewModel) {
        self.pane = pane
        settings = model.settings
        launchAtLogin = model.launchAtLogin
        notifications = model.notifications
        updates = model.updates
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
            if let update = updates.available {
                HStack {
                    Text("Version \(update.version) is available")
                    Spacer()
                    Button("Open Release Page") { NSWorkspace.shared.open(update.url) }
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
            Toggle(isOn: $settings.showLevels) {
                Text("Show volume and brightness in the island")
                Text("Replaces the macOS overlay.")
            }
            if settings.showLevels, !notifications.isTrusted {
                warning("Needs the Accessibility permission", button: "Allow", action: notifications.requestAccess)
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
