import Foundation
import ServiceManagement

/// Starts Eave when you log in, through the system's Login Items (SMAppService).
/// On by default: the first launch registers it once, after that the user decides.
final class LaunchAtLoginService: ObservableObject {
    @Published private(set) var isEnabled = false
    /// macOS can require the user to approve the login item in System Settings.
    @Published private(set) var needsApproval = false
    @Published private(set) var lastError: String?

    private static let configuredKey = "launchAtLogin.configured"

    init(applyDefault: Bool = true) {
        refresh()
        if applyDefault, !UserDefaults.standard.bool(forKey: Self.configuredKey) {
            UserDefaults.standard.set(true, forKey: Self.configuredKey)
            setEnabled(true)
        }
    }

    private var isPreview = false

    /// Fixed state for `--snapshot`.
    func setPreview(isEnabled: Bool) {
        isPreview = true
        self.isEnabled = isEnabled
        needsApproval = false
    }

    func refresh() {
        guard !isPreview else { return }
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            DiagnosticsLog.write("launch at login \(enabled ? "register" : "unregister") failed: \(error)")
        }
        refresh()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
