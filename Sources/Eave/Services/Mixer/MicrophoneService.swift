import AudioToolbox
import CoreAudio
import Foundation

/// How one microphone can be silenced.
enum MicrophoneControl { case muteSwitch, volume, none }

/// The microphones, behind a protocol so tests don't touch real ones.
protocol MicrophoneHardware {
    /// Device UIDs.
    var inputs: [String] { get }
    var defaultInput: String? { get }
    func control(of uid: String) -> MicrophoneControl
    func isMuted(_ uid: String) -> Bool
    func setMuted(_ muted: Bool, _ uid: String)
    func volume(_ uid: String) -> Double
    func setVolume(_ volume: Double, _ uid: String)
}

/// Silences every microphone that allows it and later puts each back as it was.
/// What to put back is stored before anything changes, so a crash can't leave a
/// microphone off for good.
struct MicrophoneMuter {
    private static let key = "microphone.restore"
    /// Stands for "flip the mute switch back" among the stored volumes.
    private static let muteSwitch = -1.0

    let hardware: MicrophoneHardware
    let defaults: UserDefaults

    private var stored: [String: Double] {
        get { defaults.dictionary(forKey: Self.key) as? [String: Double] ?? [:] }
        nonmutating set { defaults.set(newValue.isEmpty ? nil : newValue, forKey: Self.key) }
    }

    var hasLeftovers: Bool { !stored.isEmpty }

    /// Whether the microphone apps use by default is silent right now.
    var isDefaultSilent: Bool {
        guard let uid = hardware.defaultInput else { return false }
        switch hardware.control(of: uid) {
        case .muteSwitch: return hardware.isMuted(uid)
        case .volume: return hardware.volume(uid) == 0
        case .none: return false
        }
    }

    /// Also picks up microphones connected since. False, with everything put
    /// back, if the default one can't be silenced.
    func mute() -> Bool {
        for uid in hardware.inputs where stored[uid] == nil {
            switch hardware.control(of: uid) {
            case .muteSwitch:
                stored[uid] = Self.muteSwitch
            case .volume:
                let volume = hardware.volume(uid)
                stored[uid] = volume > 0 ? volume : 0.5 // at 0 already: "on" should still mean on
            case .none:
                continue
            }
        }
        for (uid, value) in stored where hardware.inputs.contains(uid) {
            if value == Self.muteSwitch { hardware.setMuted(true, uid) } else { hardware.setVolume(0, uid) }
        }
        if isDefaultSilent { return true }
        restore()
        return false
    }

    /// Microphones that are away keep their entry and are put back when they return.
    func restore() {
        let present = Set(hardware.inputs)
        for (uid, value) in stored where present.contains(uid) {
            if value == Self.muteSwitch { hardware.setMuted(false, uid) } else { hardware.setVolume(value, uid) }
            stored[uid] = nil
        }
    }
}

/// The microphone switch for every app at once.
final class MicrophoneService: ObservableObject {
    @Published private(set) var isMuted = false
    /// The microphone came back on without Eave: another app, or a new default device Eave can't silence.
    var onLost: (() -> Void)?

    // Calls can block on the audio server. The queue also guards `wantsMute` and `watched`.
    private let queue = DispatchQueue(label: "com.eave.microphone", qos: .userInitiated)
    private let muter = MicrophoneMuter(hardware: CoreAudioMicrophones(), defaults: .standard)
    private var wantsMute = false
    private var watched: Set<AudioDeviceID> = []
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Not in `init`: `--snapshot` runs and tests must leave the microphones alone.
    func start() {
        queue.async { [self] in muter.restore() }
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var address = AudioHAL.address(selector)
            AudioObjectAddPropertyListenerBlock(Self.system, &address, queue) { [weak self] _, _ in
                // A headset takes a moment before its controls answer.
                self?.queue.asyncAfter(deadline: .now() + 0.5) { self?.devicesChanged() }
            }
        }
    }

    /// Calls back on the main thread with the new state, or nil if the microphone can't be silenced.
    func toggle(_ completion: @escaping (Bool?) -> Void) {
        queue.async { [self] in
            let result: Bool?
            if wantsMute {
                wantsMute = false
                muter.restore()
                result = false
            } else {
                watch()
                wantsMute = muter.mute()
                result = wantsMute ? true : nil
            }
            publish()
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Never leaves a microphone off after Eave has quit.
    func tearDown() {
        queue.sync {
            wantsMute = false
            if muter.hasLeftovers { muter.restore() }
        }
    }

    private func devicesChanged() {
        guard wantsMute else {
            if muter.hasLeftovers { muter.restore() }
            return
        }
        watch()
        if !muter.mute() { lost() }
    }

    /// Follows the controls of every microphone, to notice when something else turns one on.
    private func watch() {
        for device in AudioHAL.array(Self.system, kAudioHardwarePropertyDevices, of: AudioDeviceID.self)
        where !watched.contains(device) {
            for selector in [kAudioDevicePropertyMute, kAudioHardwareServiceDeviceProperty_VirtualMainVolume] {
                var address = AudioHAL.address(selector, scope: kAudioObjectPropertyScopeInput)
                guard AudioObjectHasProperty(device, &address) else { continue }
                watched.insert(device)
                AudioObjectAddPropertyListenerBlock(device, &address, queue) { [weak self] _, _ in
                    guard let self, self.wantsMute, !self.muter.isDefaultSilent else { return }
                    self.muter.restore()
                    self.lost()
                }
            }
        }
    }

    private func lost() {
        wantsMute = false
        publish()
        DispatchQueue.main.async { [weak self] in self?.onLost?() }
    }

    private func publish() {
        let muted = wantsMute
        DispatchQueue.main.async { [weak self] in self?.isMuted = muted }
    }

    /// Fixed state for `--snapshot`.
    func setPreview(isMuted: Bool) { self.isMuted = isMuted }
}

private struct CoreAudioMicrophones: MicrophoneHardware {
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let input = kAudioObjectPropertyScopeInput
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    private var devices: [String: AudioDeviceID] {
        var result: [String: AudioDeviceID] = [:]
        for id in AudioHAL.array(Self.system, kAudioHardwarePropertyDevices, of: AudioDeviceID.self) {
            guard AudioHAL.value(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: Self.input, default: UInt32(0)) != 0,
                  let uid = AudioHAL.deviceUID(id), !uid.hasPrefix(AppVolumeTap.uidPrefix) else { continue }
            result[uid] = id
        }
        return result
    }

    var inputs: [String] { Array(devices.keys) }

    var defaultInput: String? {
        AudioHAL.deviceUID(AudioHAL.value(Self.system, kAudioHardwarePropertyDefaultInputDevice, default: AudioDeviceID(0)))
    }

    func control(of uid: String) -> MicrophoneControl {
        guard let id = devices[uid] else { return .none }
        if AudioHAL.isSettable(id, kAudioDevicePropertyMute, scope: Self.input) { return .muteSwitch }
        return AudioHAL.isSettable(id, Self.volume, scope: Self.input) ? .volume : .none
    }

    func isMuted(_ uid: String) -> Bool {
        devices[uid].map { AudioHAL.value($0, kAudioDevicePropertyMute, scope: Self.input, default: UInt32(0)) != 0 } ?? false
    }

    func setMuted(_ muted: Bool, _ uid: String) {
        guard let id = devices[uid] else { return }
        _ = AudioHAL.set(id, kAudioDevicePropertyMute, scope: Self.input, to: UInt32(muted ? 1 : 0))
    }

    /// Unreadable counts as loud, so it is never mistaken for silent.
    func volume(_ uid: String) -> Double {
        devices[uid].map { Double(AudioHAL.value($0, Self.volume, scope: Self.input, default: Float32(1))) } ?? 1
    }

    func setVolume(_ volume: Double, _ uid: String) {
        guard let id = devices[uid] else { return }
        _ = AudioHAL.set(id, Self.volume, scope: Self.input, to: Float32(volume))
    }
}
