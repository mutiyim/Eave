import AppKit
import CoreAudio

/// Takes over the volume, mute and brightness keys with an event tap.
///
/// Fail safe: a press is swallowed only if Eave can carry it out itself. The tap
/// runs on the main run loop on purpose: if Eave hangs, the tap times out and
/// macOS gets the keys back.
@MainActor
final class LevelKeyService {
    /// Called after a level was changed.
    var onChange: ((LevelReading) -> Void)?
    /// True while the island can't show anything.
    var isIslandHidden: () -> Bool = { false }

    /// A change that takes longer than this counts as stuck, and new presses go to macOS.
    private static let stallLimit: TimeInterval = 0.5
    private static let systemDefined: UInt32 = 14 // NX_SYSDEFINED

    private var isEnabled = false
    private var isObserving = false
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var access = LevelAccess()
    private var presses = LevelKeyPresses()
    /// Cached from notifications, so the tap callback never asks the window server.
    private var session = LevelSession()
    /// Start times of unfinished changes, oldest first.
    private var pending: [LevelKind: [TimeInterval]] = [:]

    // One queue each, so a stuck audio server doesn't hold up brightness.
    private let audioQueue = DispatchQueue(label: "com.eave.levels.audio", qos: .userInteractive)
    private let displayQueue = DispatchQueue(label: "com.eave.levels.display", qos: .userInteractive)
    private let output = OutputVolume()
    private let display = DisplayBrightness()
    private lazy var feedbackSound = NSSound(
        contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff",
        byReference: true)

    /// Only enable with the Accessibility permission: an active tap needs it.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled { start() } else { stop() }
    }

    // MARK: - Tap

    private func start() {
        guard isEnabled, tap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let service = Unmanaged<LevelKeyService>.fromOpaque(context).takeUnretainedValue()
            let swallow = MainActor.assumeIsolated { service.swallows(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: 1 << CGEventMask(Self.systemDefined), callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            // Can happen right after the permission was granted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
            return
        }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        observeSession()
        observeDevices()
        refreshSession()
        refreshVolumeAccess()
        refreshBrightnessAccess()
        DiagnosticsLog.write("level keys: on")
    }

    private func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        tapSource = nil
        presses.reset()
        access = LevelAccess()
        DiagnosticsLog.write("level keys: off")
    }

    /// Runs for every system-defined event, so it only looks at state that is already known.
    private func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            presses.reset()
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == Self.systemDefined, let system = NSEvent(cgEvent: event),
              let press = LevelKeyEvent(subtype: Int(system.subtype.rawValue), data1: system.data1) else { return false }
        guard session.allowsKeys else {
            presses.reset() // a key held into the lock belongs to macOS too
            return false
        }
        let modifiers = LevelKeyModifiers(event.flags)
        let canPerform = modifiers != nil && access.allows(press.key) && !isIslandHidden() && !isStalled(press.key.kind)
        let result = presses.handle(press, canPerform: canPerform)
        if result.perform, let modifiers { perform(press, modifiers) }
        return result.swallow
    }

    // MARK: - Changing the level

    private func isStalled(_ kind: LevelKind) -> Bool {
        guard let oldest = pending[kind]?.first else { return false }
        return ProcessInfo.processInfo.systemUptime - oldest > Self.stallLimit
    }

    private func perform(_ press: LevelKeyEvent, _ modifiers: LevelKeyModifiers) {
        let key = press.key
        pending[key.kind, default: []].append(ProcessInfo.processInfo.systemUptime)
        let queue = key.kind == .volume ? audioQueue : displayQueue
        queue.async { [weak self, output, display] in
            let reading = key.kind == .volume ? output.perform(key, fine: modifiers.isFine)
                                              : display?.perform(key, fine: modifiers.isFine)
            DispatchQueue.main.async {
                self?.finish(press, modifiers, reading)
            }
        }
    }

    private func finish(_ press: LevelKeyEvent, _ modifiers: LevelKeyModifiers, _ reading: LevelReading?) {
        let kind = press.key.kind
        pending[kind]?.removeFirst()
        guard let reading else {
            // Leave these keys to macOS until the device or display changes.
            switch kind {
            case .volume: access.volume = false; access.mute = false
            case .brightness: access.brightness = false
            }
            DiagnosticsLog.write("level keys: \(kind.rawValue) failed, left to macOS")
            return
        }
        onChange?(reading)
        let setting = UserDefaults.standard.bool(forKey: "com.apple.sound.beep.feedback")
        if kind == .volume, !press.isRepeat, !reading.isMuted, modifiers.playsFeedback(systemSetting: setting) {
            feedbackSound?.stop()
            feedbackSound?.play()
        }
    }

    // MARK: - Lock screen and user switching

    private func refreshSession() {
        session = LevelSession(dictionary: CGSessionCopyCurrentDictionary() as? [String: Any])
    }

    private func observeSession() {
        guard !isObserving else { return }
        let distributed = DistributedNotificationCenter.default()
        for (name, isLocked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.session.isLocked = isLocked }
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.session.isActive = false }
        }
        workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshSession() // it may come back locked
                self?.session.isActive = true
            }
        }
    }

    // MARK: - What can be changed

    private func observeDevices() {
        guard !isObserving else { return }
        isObserving = true
        var address = AudioHAL.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refreshVolumeAccess() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBrightnessAccess() }
        }
    }

    private func refreshVolumeAccess() {
        audioQueue.async { [weak self, output] in
            let found = output.access()
            DispatchQueue.main.async {
                guard let self, self.tap != nil else { return }
                self.access.volume = found.volume
                self.access.mute = found.mute
            }
        }
    }

    private func refreshBrightnessAccess() {
        displayQueue.async { [weak self, display] in
            let found = display?.target() != nil
            DispatchQueue.main.async {
                guard let self, self.tap != nil else { return }
                self.access.brightness = found
            }
        }
    }
}
