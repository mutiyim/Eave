import SwiftUI

/// Content of the Eave Settings window.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService
    @ObservedObject var notifications: NotificationService
    @ObservedObject var updates: UpdateChecker

    @State private var multipleDisplays = NSScreen.screens.count > 1

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if launchAtLogin.needsApproval {
                    HStack {
                        Text("Waiting for approval in System Settings")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                        Spacer()
                        Button("Open", action: launchAtLogin.openLoginItemsSettings)
                    }
                }
                if let error = launchAtLogin.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Island") {
                if multipleDisplays {
                    Picker("Show on", selection: $settings.displayMode) {
                        Text("Main display").tag(DisplayMode.main)
                        Text("Active display").tag(DisplayMode.active)
                    }
                }
                Picker("Open the island", selection: $settings.openMode) {
                    Text("On hover").tag(OpenMode.hover)
                    Text("On click").tag(OpenMode.click)
                }
                if settings.openMode == .hover {
                    LabeledContent("Opening delay") {
                        HStack {
                            Slider(value: $settings.openingDelay, in: SettingsStore.openingDelayRange)
                            Text("\(settings.openingDelay.formatted(.number.precision(.fractionLength(2)))) s")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                Toggle("Swipe gestures", isOn: $settings.swipeGestures)
                Toggle("File shelf", isOn: $settings.fileShelf)
                Toggle("Hide in full screen", isOn: $settings.hideInFullScreen)
                Toggle("Show volume and brightness in the island", isOn: $settings.showLevels)
                if settings.showLevels, !notifications.isTrusted {
                    HStack {
                        Text("Needs the Accessibility permission")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                        Spacer()
                        Button("Allow", action: notifications.requestAccess)
                    }
                }
                LabeledContent("Live activity width") {
                    HStack {
                        Slider(value: $settings.compactSideWidth, in: SettingsStore.widthRange, step: 1)
                        Text("\(Int(settings.compactSideWidth)) px")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $settings.checkForUpdates)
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
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: launchAtLogin.refresh)
        .onChange(of: settings.checkForUpdates) { updates.checkIfDue() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            multipleDisplays = NSScreen.screens.count > 1
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // Only react to our own window, not other Eave panels.
            if (note.object as? NSWindow)?.title == SettingsWindowController.title {
                launchAtLogin.refresh()
            }
        }
    }
}
