import AppKit
import Carbon.HIToolbox

/// Decides which modifier events are Caps Lock really changing. The key alone doesn't
/// say so: it can also be set to switch the keyboard language.
struct CapsLockTracker {
    private var isOn: Bool

    init(isOn: Bool) { self.isOn = isOn }

    /// Feed every modifier event. Returns the new state when the key just changed it.
    mutating func observe(keyCode: UInt16, isOn: Bool) -> Bool? {
        defer { self.isOn = isOn }
        return keyCode == UInt16(kVK_CapsLock) && isOn != self.isOn ? isOn : nil
    }
}

/// Reports when Caps Lock goes on or off. Listens to modifier keys only, never to typing.
@MainActor
final class CapsLockMonitor {
    var onChange: ((Bool) -> Void)?

    private var monitors: [Any] = []
    private var tracker = CapsLockTracker(isOn: false)

    /// Events from other apps need the Accessibility permission.
    func setEnabled(_ enabled: Bool) {
        guard enabled == monitors.isEmpty else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard enabled else { return }
        tracker = CapsLockTracker(isOn: NSEvent.modifierFlags.contains(.capsLock))
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            },
        ].compactMap { $0 }
    }

    private func handle(_ event: NSEvent) {
        if let isOn = tracker.observe(keyCode: event.keyCode, isOn: event.modifierFlags.contains(.capsLock)) { onChange?(isOn) }
    }
}
