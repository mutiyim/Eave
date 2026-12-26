import AppKit
import CoreAudio

struct MixerApp: Identifiable, Equatable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
    let icon: NSImage?
    var isPlaying: Bool
    var volume: Float
    var isMuted: Bool

    static func == (lhs: MixerApp, rhs: MixerApp) -> Bool {
        lhs.bundleID == rhs.bundleID && lhs.name == rhs.name && lhs.isPlaying == rhs.isPlaying
            && lhs.volume == rhs.volume && lhs.isMuted == rhs.isMuted
    }
}

/// Per-app volume. Lists apps that play audio and, only for apps whose volume
/// was changed, runs an `AppVolumeTap`. At 100% nothing is tapped, so there is
/// no extra latency or risk for apps you don't touch.
final class MixerService: ObservableObject {
    static let maxVolume: Float = 1.5

    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var permission = AudioCapturePermission.status
    @Published private(set) var lastError: String?

    private struct Setting: Codable { var volume: Float; var isMuted: Bool }
    private static let defaultsKey = "mixer.settings"

    private var settings: [String: Setting]
    private var taps: [String: AppVolumeTap] = [:]
    /// Pending "remove tap" jobs for apps set back to 100%. Removing a tap right
    /// away would rebuild the audio path every time a drag crosses 100%, which
    /// causes dropouts, so it waits until the app has stayed at 100% for a moment.
    private var pendingRemovals: [String: DispatchWorkItem] = [:]
    private static let removalDelay: TimeInterval = 2
    private var processes: [String: [AudioObjectID]] = [:] // bundle id -> process objects
    private var timer: Timer?
    private var isPreview = false
    private let ownBundleID = Bundle.main.bundleIdentifier

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Setting].self, from: data) {
            settings = saved
        } else {
            settings = [:]
        }

        // Apps starting or stopping audio change the process list; that event is
        // enough while the mixer is hidden, so there is no polling then.
        var processList = AudioHAL.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processList, .main) { [weak self] _, _ in
            self?.refresh()
        }

        // Rebuild taps when the output device changes (e.g. headphones plugged in).
        var address = AudioHAL.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.rebuildAllTaps()
        }
        refresh()
    }

    /// True while the mixer tab is on screen. "Is this app playing right now"
    /// has no change notification, so it is polled, but only while you can see it.
    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            timer?.invalidate()
            timer = nil
            if isVisible {
                refresh()
                let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
                timer.tolerance = 0.2
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
        }
    }

    // MARK: - User actions

    func setVolume(_ volume: Float, for bundleID: String) {
        var value = min(max(volume, 0), Self.maxVolume)
        if abs(value - 1) < 0.03 { value = 1 } // snap to 100%
        update(bundleID) { $0.volume = value }
    }

    func toggleMute(_ bundleID: String) {
        update(bundleID) { $0.isMuted.toggle() }
    }

    func reset(_ bundleID: String) {
        update(bundleID) { $0 = Setting(volume: 1, isMuted: false) }
    }

    func requestPermission() {
        AudioCapturePermission.requestAccess { [weak self] _ in
            self?.permission = AudioCapturePermission.status
            self?.applyAll()
        }
    }

    func openPermissionSettings() {
        AudioCapturePermission.openSettings()
    }

    /// Called when Eave quits so every app gets its normal audio back right away.
    func tearDown() {
        pendingRemovals.values.forEach { $0.cancel() }
        pendingRemovals.removeAll()
        taps.values.forEach { $0.stop() }
        taps.removeAll()
    }

    private func update(_ bundleID: String, _ change: (inout Setting) -> Void) {
        var setting = settings[bundleID] ?? Setting(volume: 1, isMuted: false)
        change(&setting)
        if setting.volume == 1 && !setting.isMuted {
            settings[bundleID] = nil
        } else {
            settings[bundleID] = setting
        }
        save()
        apply(bundleID)
        publishApps()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    // MARK: - Process discovery

    /// Picks up a change made in System Settings.
    func refreshPermission() {
        guard !isPreview else { return }
        let status = AudioCapturePermission.status
        if status != permission {
            permission = status
            DiagnosticsLog.write("mixer permission: \(status)")
        }
    }

    func refresh() {
        guard !isPreview else { return }
        refreshPermission()

        var grouped: [String: [AudioObjectID]] = [:]
        var playing = Set<String>()
        for process in AudioProcess.all() {
            guard let app = ResponsibleApp.app(for: process.pid),
                  let bundleID = app.bundleIdentifier, bundleID != ownBundleID else { continue }
            grouped[bundleID, default: []].append(process.objectID)
            if process.isPlaying { playing.insert(bundleID) }
        }

        // Recreate a tap if the app's set of audio processes changed (a new browser tab helper…).
        for (bundleID, ids) in grouped where Set(ids) != Set(processes[bundleID] ?? []) {
            processes[bundleID] = ids
            if taps[bundleID] != nil {
                taps[bundleID] = nil
                apply(bundleID)
            }
        }
        for bundleID in processes.keys where grouped[bundleID] == nil {
            processes[bundleID] = nil
            taps[bundleID] = nil // app quit
        }
        for bundleID in settings.keys where taps[bundleID] == nil && grouped[bundleID] != nil {
            apply(bundleID)
        }

        playingApps = playing
        publishApps()
    }

    private var playingApps = Set<String>()

    private func publishApps() {
        guard !isPreview else { return }
        // Show apps that are playing, plus running apps you already adjusted.
        let visible = Set(playingApps).union(settings.keys.filter { processes[$0] != nil })
        let list = visible.compactMap { bundleID -> MixerApp? in
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
            let setting = settings[bundleID] ?? Setting(volume: 1, isMuted: false)
            return MixerApp(bundleID: bundleID, name: app.localizedName ?? bundleID, icon: app.icon,
                            isPlaying: playingApps.contains(bundleID),
                            volume: setting.volume, isMuted: setting.isMuted)
        }
        .sorted { ($0.isPlaying ? 0 : 1, $0.name) < ($1.isPlaying ? 0 : 1, $1.name) }
        if list != apps { apps = list }
    }

    // MARK: - Taps

    private func targetGain(for setting: Setting) -> Float {
        setting.isMuted ? 0 : setting.volume
    }

    private func applyAll() {
        for bundleID in settings.keys { apply(bundleID) }
    }

    /// Makes the tap state match the setting for one app.
    private func apply(_ bundleID: String) {
        guard let setting = settings[bundleID] else {
            // Back to 100%: play at unity now, remove the tap once the slider settles.
            guard let tap = taps[bundleID] else { return }
            tap.gain.value = 1
            scheduleRemoval(of: bundleID)
            return
        }
        pendingRemovals.removeValue(forKey: bundleID)?.cancel()
        let gain = targetGain(for: setting)
        if let tap = taps[bundleID] {
            tap.gain.value = gain
            return
        }
        guard let ids = processes[bundleID], !ids.isEmpty else { return }

        // Without permission a tap would mute the app and play silence.
        switch AudioCapturePermission.status {
        case .granted:
            break
        case .notDetermined:
            requestPermission()
            return
        case .denied:
            permission = .denied
            return
        }

        do {
            taps[bundleID] = try AppVolumeTap(processObjectIDs: ids,
                                              outputDevice: AudioHAL.defaultOutputDevice,
                                              gain: gain)
            lastError = nil
            DiagnosticsLog.write("mixer tap on: \(bundleID) processes=\(ids.count) gain=\(gain)")
        } catch {
            lastError = String(localized: "Couldn't change the volume (\(String(describing: error)))")
            DiagnosticsLog.write("mixer tap failed for \(bundleID): \(error)")
        }
    }

    private func scheduleRemoval(of bundleID: String) {
        guard pendingRemovals[bundleID] == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRemovals[bundleID] = nil
            guard self.settings[bundleID] == nil, self.taps.removeValue(forKey: bundleID) != nil else { return }
            DiagnosticsLog.write("mixer tap off: \(bundleID)")
        }
        pendingRemovals[bundleID] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.removalDelay, execute: work)
    }

    private func rebuildAllTaps() {
        let active = Array(taps.keys)
        taps.removeAll()
        active.forEach(apply)
    }

    /// Replaces the list with fixed data (used by `--snapshot`).
    func setPreview(_ apps: [MixerApp]) {
        isPreview = true
        permission = .granted
        self.apps = apps
    }
}
