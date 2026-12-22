import AppKit

/// Hands files to the system's AirDrop window.
@MainActor
final class AirDrop: NSObject, NSSharingServiceDelegate {
    /// True from opening the window until it is done or cancelled.
    var isSending = false
    private var service: NSSharingService?

    override init() {
        super.init()
        // In case the window closes without a callback: going to another app lets go.
        NotificationCenter.default.addObserver(self, selector: #selector(letGo),
                                               name: NSApplication.didResignActiveNotification, object: nil)
    }

    @objc private func letGo() { isSending = false }

    /// With no files yet (a file promise), asks whether AirDrop can send files at all.
    static func canSend(_ urls: [URL]) -> Bool {
        let items = urls.isEmpty ? [Bundle.main.executableURL].compactMap { $0 } : urls
        return NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: items) == true
    }

    func send(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls) else { return }
        service.delegate = self
        self.service = service
        isSending = true
        // Eave has no Dock icon; without this the window can open behind others.
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        isSending = false
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        isSending = false
    }
}
