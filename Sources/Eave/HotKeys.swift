import AppKit
import Carbon.HIToolbox

/// Keys that reach Eave whichever app is in front. Uses Carbon hot keys: they
/// need no permission, and Eave sees only the keys it registered.
@MainActor
final class HotKeys {
    enum Key: UInt32, CaseIterable {
        /// Opens and closes the island: ⌃⌥⌘E.
        case toggle = 1
        /// Only while an island opened from the keyboard is on screen.
        case close, previousTab, nextTab, action
        /// Turns the microphone off and on: ⌃⌥⌘M.
        case microphone

        static let whileOpen: [Key] = [.close, .previousTab, .nextTab, .action]

        fileprivate var code: Int {
            switch self {
            case .toggle: return kVK_ANSI_E
            case .close: return kVK_Escape
            case .previousTab: return kVK_LeftArrow
            case .nextTab: return kVK_RightArrow
            case .action: return kVK_Space
            case .microphone: return kVK_ANSI_M
            }
        }

        fileprivate var modifiers: Int { [.toggle, .microphone].contains(self) ? controlKey | optionKey | cmdKey : 0 }
    }

    var onPress: ((Key) -> Void)?

    private static let signature: OSType = 0x4541_5645 // "EAVE"
    private var registered: [Key: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    func setEnabled(_ enabled: Bool, _ keys: [Key]) {
        if enabled { installHandler() }
        for key in keys {
            if enabled, registered[key] == nil {
                var ref: EventHotKeyRef?
                let status = RegisterEventHotKey(UInt32(key.code), UInt32(key.modifiers),
                                                 EventHotKeyID(signature: Self.signature, id: key.rawValue),
                                                 GetApplicationEventTarget(), 0, &ref)
                if let ref, status == noErr {
                    registered[key] = ref
                } else {
                    DiagnosticsLog.write("hot key \(key) not registered (\(status))")
                }
            } else if !enabled, let ref = registered.removeValue(forKey: key) {
                UnregisterEventHotKey(ref)
            }
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Lives as long as the app, like its owner, so the unretained pointer stays valid.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let context,
                  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == HotKeys.signature, let key = Key(rawValue: id.id)
            else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            // Carbon delivers application events on the main thread.
            MainActor.assumeIsolated { keys.onPress?(key) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
