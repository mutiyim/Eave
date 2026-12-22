import AppKit
import CoreAudio

/// Small typed wrappers around `AudioObjectGetPropertyData`.
enum AudioHAL {
    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, default fallback: T) -> T {
        var addr = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<T>.size)
        var value = fallback
        let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value)
        return status == noErr ? value : fallback
    }

    static func isSettable(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> Bool {
        var addr = address(selector, scope: scope)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &addr)
            && AudioObjectIsPropertySettable(object, &addr, &settable) == noErr && settable.boolValue
    }

    static func set<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                        scope: AudioObjectPropertyScope, to newValue: T) -> Bool {
        var addr = address(selector, scope: scope)
        var value = newValue
        return AudioObjectSetPropertyData(object, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static func array<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, of _: T.Type) -> [T] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        let buffer = UnsafeMutablePointer<T>.allocate(capacity: count)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buffer) == noErr else { return [] }
        return Array(UnsafeBufferPointer(start: buffer, count: Int(size) / MemoryLayout<T>.stride))
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static var defaultOutputDevice: AudioDeviceID {
        value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
              default: AudioDeviceID(kAudioObjectUnknown))
    }

    static func deviceUID(_ device: AudioDeviceID) -> String? {
        string(device, kAudioDevicePropertyDeviceUID)
    }
}

/// One process that Core Audio knows about (macOS 14.2+ "process objects").
struct AudioProcess {
    let objectID: AudioObjectID
    let pid: pid_t
    let bundleID: String?
    let isPlaying: Bool

    static func all() -> [AudioProcess] {
        AudioHAL.array(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList,
                        of: AudioObjectID.self)
            .map { id in
                AudioProcess(
                    objectID: id,
                    pid: AudioHAL.value(id, kAudioProcessPropertyPID, default: pid_t(-1)),
                    bundleID: AudioHAL.string(id, kAudioProcessPropertyBundleID),
                    isPlaying: AudioHAL.value(id, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0
                )
            }
    }
}

/// Maps helper processes to the app the user sees. Browsers play audio from
/// helpers (Chrome Helper, Safari's WebKit GPU process); the kernel's
/// "responsible process" points back at the browser itself.
enum ResponsibleApp {
    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t

    private static let responsibleFunction: ResponsibleFunction? = {
        // RTLD_DEFAULT is -2 on Darwin.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                 "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    /// The regular (Dock) app behind `pid`. System agents such as Control Center,
    /// loginwindow or Siri are left out of the mixer.
    static func app(for pid: pid_t) -> NSRunningApplication? {
        func userApp(_ pid: pid_t) -> NSRunningApplication? {
            guard let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular,
                  app.bundleURL?.pathExtension == "app" else { return nil }
            return app
        }
        if let responsible = responsibleFunction?(pid), responsible > 0, let app = userApp(responsible) {
            return app
        }
        return userApp(pid)
    }
}
