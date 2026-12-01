import SwiftUI

/// Content of the Eave Settings window.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService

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
                Toggle("Hide in full screen", isOn: $settings.hideInFullScreen)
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

            Section {
                HStack {
                    Text("Eave \(version)")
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
