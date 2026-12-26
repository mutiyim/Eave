import Combine
import SwiftUI

/// The guide shown once, on the first launch, and from the menu bar menu after that:
/// how to use the island, then what each permission is for. Two pages, so it fits small displays.
struct WelcomeView: View {
    enum Page: CaseIterable { case basics, permissions }

    @ObservedObject var model: NotchViewModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService
    @ObservedObject var notifications: NotificationService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var mixer: MixerService
    let onDone: () -> Void

    @State private var page: Page
    /// The first step is ticked off as soon as the island has been opened.
    @State private var hasOpenedIsland = false
    /// Stored, because one made in `body` would start over with every redraw.
    private let ticker = Timer.publish(every: 1, tolerance: 0.2, on: .main, in: .common).autoconnect()

    @MainActor
    init(model: NotchViewModel, page: Page = .basics, onDone: @escaping () -> Void) {
        self.model = model
        _page = State(initialValue: page)
        settings = model.settings
        launchAtLogin = model.launchAtLogin
        notifications = model.notifications
        calendar = model.calendar
        mixer = model.mixer
        self.onDone = onDone
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                switch page {
                case .basics:
                    basics
                    Section {
                        Toggle("Launch at login", isOn: Binding(
                            get: { launchAtLogin.isEnabled },
                            set: { launchAtLogin.setEnabled($0) }
                        ))
                    }
                case .permissions:
                    permissions
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .frame(width: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(model.$isExpanded) { if $0 { hasOpenedIsland = true } }
        // The switches are flipped in System Settings, which doesn't tell Eave.
        // The window is thrown away when it closes, and this timer with it.
        .onReceive(ticker) { _ in
            calendar.refreshAccess()
            mixer.refreshPermission()
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Image(nsImage: Snapshot.isRendering ? Snapshot.flattened(NSApp.applicationIconImage) : NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("Welcome to Eave")
                .font(.title2.bold())
            Text("Your notch now shows music, messages, events and timers.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 20)
        .padding(.horizontal, 24)
    }

    // MARK: - Basics

    private var basics: some View {
        Section("The basics") {
            row(symbol: hasOpenedIsland ? "checkmark.circle.fill" : "cursorarrow.rays",
                tint: hasOpenedIsland ? .green : .accentColor,
                title: settings.openMode == .hover ? "Rest the pointer on the notch" : "Click the notch",
                detail: hasOpenedIsland ? "That's it. Move the pointer away to close the island."
                                        : "Try it now: the island opens at the top center of the screen.")
            if settings.swipeGestures {
                row(symbol: "hand.draw", title: "Swipe gestures",
                    detail: "Two fingers over the island: sideways to skip songs or change tabs, down to open, up to close.")
            }
            if settings.keyboardShortcut {
                row(symbol: "keyboard", title: "Keyboard shortcut ⌃⌥⌘E", detail: "Arrow keys change tabs, Esc closes.")
            }
            if settings.fileShelf {
                row(symbol: "tray.and.arrow.down", title: "File shelf",
                    detail: "Drag files to the notch to keep them at hand or AirDrop them.")
            }
        }
    }

    // MARK: - Permissions

    private var permissions: some View {
        Section {
            row(symbol: "bell.badge", title: "Notifications and volume keys",
                detail: "Accessibility: to read banners on screen and receive the volume and brightness keys.") {
                access(granted: notifications.isTrusted, denied: false,
                       request: notifications.requestAccess, openSettings: notifications.openPrivacySettings)
            }
            row(symbol: "calendar", title: "Upcoming events",
                detail: "Calendars: to show your events and remind you before they start.") {
                access(granted: calendar.access == .granted, denied: calendar.access == .denied,
                       request: calendar.requestAccess, openSettings: calendar.openPrivacySettings)
            }
            row(symbol: "slider.horizontal.3", title: "Volume for each app",
                detail: "System Audio Recording: to change the volume. Eave never saves any sound.") {
                access(granted: mixer.permission == .granted, denied: mixer.permission == .denied,
                       request: mixer.requestPermission, openSettings: mixer.openPermissionSettings)
            }
        } header: {
            Text("Permissions")
        } footer: {
            Text("All optional. Allow only what you want to use; music, timers and the shelf work without them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func access(granted: Bool, denied: Bool, request: @escaping () -> Void,
                        openSettings: @escaping () -> Void) -> some View {
        if granted {
            Label("Allowed", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if denied {
            // macOS asks only once; after a "no" the switch is in System Settings.
            Button("Open Settings", action: openSettings)
        } else {
            Button("Allow", action: request)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Label("Settings and this guide are in the menu bar.", systemImage: "drop.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            switch page {
            case .basics:
                Button("Continue") { page = .permissions }
                    .keyboardShortcut(.defaultAction)
            case .permissions:
                Button("Back") { page = .basics }
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    // MARK: - Rows

    private func row(symbol: String, tint: Color = .accentColor, title: LocalizedStringKey, detail: LocalizedStringKey,
                     @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
                .fixedSize()
        }
    }
}
