import AudioToolbox
import CoreAudio
import Foundation

/// Volume and mute of the default output device. Calls can block on the audio
/// server, so LevelKeyService makes them all on one background
/// queue. That queue also guards `last`, hence `@unchecked Sendable`.
final class OutputVolume: @unchecked Sendable {
    /// The last step set. Some devices report a new volume late, which would lose steps on key repeat.
    private var last: (device: AudioDeviceID, value: Double, time: TimeInterval)?

    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    private static let mute = kAudioDevicePropertyMute
    private static let output = kAudioDevicePropertyScopeOutput

    func access() -> (volume: Bool, mute: Bool) { Self.access(to: AudioHAL.defaultOutputDevice) }

    private static func access(to device: AudioDeviceID) -> (volume: Bool, mute: Bool) {
        guard device != kAudioObjectUnknown,
              AudioHAL.value(device, kAudioDevicePropertyTransportType, default: UInt32(0)) != kAudioDeviceTransportTypeAggregate,
              AudioHAL.isSettable(device, volume, scope: output) else { return (false, false) }
        if AudioHAL.isSettable(device, mute, scope: output) { return (true, true) }
        // Muted in a way Eave can't undo (read-only or per channel), volume up would stay silent.
        let hasOtherMute = (UInt32(0)...2).contains { element in
            var address = AudioObjectPropertyAddress(mSelector: mute, mScope: output, mElement: element)
            return AudioObjectHasProperty(device, &address)
        }
        return (!hasOtherMute, false)
    }

    /// Carries out one key press. Nil if the device refused.
    func perform(_ key: LevelKey, fine: Bool) -> LevelReading? {
        let device = AudioHAL.defaultOutputDevice
        let access = Self.access(to: device)
        let current = Double(AudioHAL.value(device, Self.volume, scope: Self.output, default: Float32(-1)))
        guard access.volume, current >= 0 else { return nil }
        let isMuted = access.mute && AudioHAL.value(device, Self.mute, scope: Self.output, default: UInt32(0)) != 0

        if key == .mute {
            guard access.mute, AudioHAL.set(device, Self.mute, scope: Self.output, to: UInt32(isMuted ? 0 : 1)) else { return nil }
            return LevelReading(kind: .volume, value: current, isMuted: !isMuted)
        }

        let now = ProcessInfo.processInfo.systemUptime
        let recent = last.flatMap { $0.device == device && now - $0.time < 0.5 ? $0.value : nil }
        let up = key == .volumeUp
        let next = LevelStep.next(from: recent ?? current, up: up, fine: fine)
        guard AudioHAL.set(device, Self.volume, scope: Self.output, to: Float32(next)) else { return nil }
        last = (device, next, now)
        if up, isMuted {
            guard AudioHAL.set(device, Self.mute, scope: Self.output, to: UInt32(0)) else { return nil }
        }
        return LevelReading(kind: .volume, value: next, isMuted: isMuted && !up)
    }
}
