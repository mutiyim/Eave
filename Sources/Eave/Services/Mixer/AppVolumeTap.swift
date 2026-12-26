import CoreAudio
import Foundation

/// Gain shared between the main thread (writer) and the real-time audio thread
/// (reader). A 32-bit aligned float load/store is atomic on Apple silicon and
/// Intel, so no lock is needed (locks are not allowed on the audio thread).
final class GainControl {
    private let target = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// Only touched by the audio thread: the gain applied at the end of the last buffer.
    fileprivate let current = UnsafeMutablePointer<Float>.allocate(capacity: 1)

    init(_ gain: Float) {
        target.initialize(to: gain)
        current.initialize(to: gain)
    }

    deinit {
        target.deallocate()
        current.deallocate()
    }

    var value: Float {
        get { target.pointee }
        set { target.pointee = newValue }
    }

    fileprivate var targetPointer: UnsafeMutablePointer<Float> { target }
}

/// Re-plays one app's audio at a different volume.
///
/// A Core Audio process tap captures the app's output and mutes the original
/// (`mutedWhenTapped`). A private aggregate device made of the current output
/// device plus that tap runs an IO proc that copies the tapped audio to the
/// speakers with the gain applied. If Eave quits or crashes, the private tap
/// goes away with it and the app's normal audio comes back.
final class AppVolumeTap {
    enum TapError: Error {
        case noOutputDevice
        case status(String, OSStatus)
    }

    let processObjectIDs: [AudioObjectID]
    let outputDevice: AudioDeviceID
    let gain: GainControl

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    /// Marks Eave's own devices, which are not for choosing.
    static let uidPrefix = "eave-"

    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?

    init(processObjectIDs: [AudioObjectID], outputDevice: AudioDeviceID, gain: Float) throws {
        self.processObjectIDs = processObjectIDs
        self.outputDevice = outputDevice
        self.gain = GainControl(gain)
        do {
            try start()
        } catch {
            stop()
            throw error
        }
    }

    deinit {
        stop()
    }

    private func start() throws {
        guard outputDevice != kAudioObjectUnknown, let outputUID = AudioHAL.deviceUID(outputDevice) else {
            throw TapError.noOutputDevice
        }

        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.uuid = UUID()
        description.name = "Eave volume tap"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check("create process tap", AudioHardwareCreateProcessTap(description, &tapID))

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Eave volume",
            kAudioAggregateDeviceUIDKey: Self.uidPrefix + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check("create aggregate device",
                  AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID))

        // The aggregate's input buffers start with the output device's own inputs
        // (e.g. a USB interface's microphones); the tap's buffers come after them.
        let skip = AppVolumeTap.inputBufferCount(of: outputDevice)
        let targetGain = gain.targetPointer
        let currentGain = gain.current
        try check("create IO proc", AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil) {
            _, inputData, _, outputData, _ in
            AppVolumeTap.render(input: inputData, skipping: skip, output: outputData,
                                target: targetGain.pointee, current: currentGain)
        })
        try check("start device", AudioDeviceStart(aggregateID, ioProcID))
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(aggregateID, ioProcID)
                AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        ioProcID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw TapError.status(step, status) }
    }

    private static func inputBufferCount(of device: AudioDeviceID) -> Int {
        var addr = AudioHAL.address(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        return Int(raw.assumingMemoryBound(to: AudioBufferList.self).pointee.mNumberBuffers)
    }

    /// Real-time audio thread: no allocation, no locks, no Swift runtime calls.
    /// Copies the tap (input) to the speakers (output), ramping the gain across
    /// the buffer so volume changes don't click. Handles interleaved and
    /// one-buffer-per-channel layouts on both sides.
    private static func render(input: UnsafePointer<AudioBufferList>,
                               skipping skip: Int,
                               output: UnsafeMutablePointer<AudioBufferList>,
                               target: Float,
                               current: UnsafeMutablePointer<Float>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)

        // Start from silence so unmatched channels never play garbage.
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        let tapBuffers = inputs.count - skip
        guard tapBuffers > 0, let first = inputs[skip].mData, inputs[skip].mNumberChannels > 0 else { return }

        // Source layout: one interleaved buffer, or one mono buffer per channel.
        let interleaved = tapBuffers == 1
        let sourceChannels = interleaved ? Int(inputs[skip].mNumberChannels) : tapBuffers
        let sourceFrames = Int(inputs[skip].mDataByteSize)
            / (MemoryLayout<Float>.size * (interleaved ? sourceChannels : 1))
        let firstSamples = first.assumingMemoryBound(to: Float.self)
        let start = current.pointee

        var outputChannelBase = 0
        for buffer in outputs {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self), buffer.mNumberChannels > 0 else { continue }
            let channels = Int(buffer.mNumberChannels)
            let frames = min(sourceFrames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))
            guard frames > 0 else { continue }
            let step = (target - start) / Float(frames)
            for channel in 0..<channels {
                // Stereo tap: map any number of output channels onto L/R.
                let sourceChannel = (outputChannelBase + channel) % sourceChannels
                let samples: UnsafeMutablePointer<Float>
                let stride: Int
                if interleaved {
                    samples = firstSamples + sourceChannel
                    stride = sourceChannels
                } else {
                    guard let data = inputs[skip + sourceChannel].mData else { continue }
                    samples = data.assumingMemoryBound(to: Float.self)
                    stride = 1
                }
                for frame in 0..<frames {
                    let g = start + step * Float(frame + 1)
                    let sample = samples[frame * stride] * g
                    data[frame * channels + channel] = min(max(sample, -1), 1)
                }
            }
            outputChannelBase += channels
        }
        current.pointee = target
    }
}
