import AppKit
import CoreAudio

/// A device sound can go to.
struct AudioDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    var symbol: String
    /// Bluetooth audio or the headphone jack: worth a word when it connects.
    let isHeadphones: Bool

    static func symbol(name: String, transport: UInt32, isJack: Bool) -> String {
        if isJack { return "headphones" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if name.localizedCaseInsensitiveContains("AirPods Max") { return "airpodsmax" }
            if name.localizedCaseInsensitiveContains("AirPods Pro") { return "airpodspro" }
            if name.localizedCaseInsensitiveContains("AirPods") { return "airpods" }
            return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return "hifispeaker.fill"
        }
    }
}

/// Spots headphones that were not there a moment ago.
struct ConnectionTracker {
    /// A headset that drops out and comes back this fast only changed its audio profile.
    static let flicker: TimeInterval = 10
    private var lastSeen: [String: Date]?
    private var present: Set<String> = []

    /// Feed every reading. The first one only records what is connected.
    mutating func observe(_ devices: [AudioDevice], at now: Date) -> AudioDevice? {
        let uids = Set(devices.map(\.uid))
        defer {
            var seen = lastSeen ?? [:]
            for uid in uids.union(present) { seen[uid] = now }
            lastSeen = seen
            present = uids
        }
        guard let lastSeen else { return nil }
        return devices.first { device in
            device.isHeadphones && !present.contains(device.uid)
                && lastSeen[device.uid].map { now.timeIntervalSince($0) > Self.flicker } ?? true
        }
    }
}

/// Decides when a device's falling charge is worth a word: once at 20 % and once at 10 %.
struct LowBatteryTracker {
    private static let limits = [10, 20]
    /// Counts as charged again; a little above the limit, so a wavering reading doesn't repeat the warning.
    private static let recovered = 25
    private var warned: [String: Int] = [:]

    mutating func observe(_ level: Int, of uid: String) -> Bool {
        if level > Self.recovered { warned[uid] = nil }
        guard let limit = Self.limits.first(where: { level <= $0 }), limit < warned[uid] ?? .max else { return false }
        warned[uid] = limit
        return true
    }
}

/// The output devices macOS offers, and which one is in use.
final class AudioDevices: ObservableObject {
    @Published private(set) var outputs: [AudioDevice] = []
    @Published private(set) var currentID = AudioDeviceID(kAudioObjectUnknown)
    /// Headphones connected while Eave was running.
    var onConnect: ((AudioDevice, BluetoothDetails) -> Void)?

    /// The charge of connected headphones got low.
    var onLowBattery: ((AudioDevice, BluetoothDetails) -> Void)?

    /// macOS doesn't announce the charge, so it has to be asked for.
    private static let batteryInterval: TimeInterval = 5 * 60
    private var batteryTimer: Timer?
    private var batteryTracker = LowBatteryTracker()
    /// Unanswered questions in a row per device; one that never reports its charge is left alone.
    private var silent: [String: Int] = [:]
    private var checksBattery = false

    private var tracker = ConnectionTracker()
    private var isPreview = false
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    var current: AudioDevice? { outputs.first { $0.id == currentID } }

    init() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioHAL.address(selector)
            AudioObjectAddPropertyListenerBlock(Self.system, &address, .main) { [weak self] _, _ in self?.refresh() }
        }
        refresh()
    }

    /// The same switch as in Control Center: it moves all sound.
    func select(_ device: AudioDevice) {
        if !AudioHAL.set(Self.system, kAudioHardwarePropertyDefaultOutputDevice,
                         scope: kAudioObjectPropertyScopeGlobal, to: device.id) {
            DiagnosticsLog.write("output device not changed")
        }
        refresh()
    }

    private func refresh() {
        guard !isPreview else { return }
        let devices = Self.readOutputs()
        if devices != outputs { outputs = devices }
        let current = AudioHAL.defaultOutputDevice
        if current != currentID { currentID = current }

        if let device = tracker.observe(devices, at: Date()), onConnect != nil {
            BluetoothDetails.read(for: [device]) { [weak self] in
                let details = $0[device.uid] ?? BluetoothDetails()
                // The greeting already names the charge.
                if let level = details.battery { _ = self?.batteryTracker.observe(level, of: device.uid) }
                self?.onConnect?(device, details)
            }
        }
        silent = silent.filter { entry in devices.contains { $0.uid == entry.key } }
        updateBatteryTimer()
    }

    func setBatteryChecks(_ enabled: Bool) {
        guard enabled != checksBattery else { return }
        checksBattery = enabled
        updateBatteryTimer()
        if enabled { checkBatteries() }
    }

    private var batteryCandidates: [AudioDevice] {
        outputs.filter { BluetoothDetails.address($0.uid) != nil && silent[$0.uid, default: 0] < 3 }
    }

    /// Runs only while there is something to ask about.
    private func updateBatteryTimer() {
        guard checksBattery, !batteryCandidates.isEmpty else {
            batteryTimer?.invalidate()
            batteryTimer = nil
            return
        }
        guard batteryTimer == nil else { return }
        let timer = Timer(timeInterval: Self.batteryInterval, repeats: true) { [weak self] _ in self?.checkBatteries() }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        batteryTimer = timer
    }

    private func checkBatteries() {
        let devices = batteryCandidates
        guard !devices.isEmpty else { return }
        BluetoothDetails.read(for: devices) { [weak self] found in
            guard let self, self.checksBattery else { return }
            for device in devices {
                guard let details = found[device.uid], let level = details.battery else {
                    self.silent[device.uid, default: 0] += 1
                    continue
                }
                self.silent[device.uid] = 0
                if self.batteryTracker.observe(level, of: device.uid) { self.onLowBattery?(device, details) }
            }
            self.updateBatteryTimer()
        }
    }

    private static func readOutputs() -> [AudioDevice] {
        let output = kAudioObjectPropertyScopeOutput
        return AudioHAL.array(system, kAudioHardwarePropertyDevices, of: AudioDeviceID.self).compactMap { id in
            guard AudioHAL.value(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: output, default: UInt32(0)) != 0,
                  AudioHAL.value(id, kAudioDevicePropertyIsHidden, default: UInt32(0)) == 0,
                  let uid = AudioHAL.deviceUID(id), !uid.hasPrefix(AppVolumeTap.uidPrefix),
                  let name = AudioHAL.string(id, kAudioObjectPropertyName) else { return nil }
            let transport = AudioHAL.value(id, kAudioDevicePropertyTransportType, default: UInt32(0))
            let isJack = AudioHAL.value(id, kAudioDevicePropertyDataSource, scope: output, default: UInt32(0)) == 0x6864_706E // "hdpn"
            let isBluetooth = [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport)
            return AudioDevice(id: id, uid: uid, name: name,
                               symbol: AudioDevice.symbol(name: name, transport: transport, isJack: isJack),
                               isHeadphones: isJack || isBluetooth)
        }
    }

    /// Fixed devices for `--snapshot`.
    func setPreview(_ devices: [AudioDevice]) {
        isPreview = true
        outputs = devices
        currentID = devices.first?.id ?? 0
    }
}

/// What System Information knows about a connected Bluetooth device. macOS has no
/// public API for its battery, and many devices don't report one.
struct BluetoothDetails: Equatable {
    var battery: Int?
    var isSpeaker = false

    /// The results are keyed by device UID.
    static func read(for devices: [AudioDevice], _ completion: @escaping ([String: BluetoothDetails]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json", "-timeout", "3"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            var details: [String: BluetoothDetails] = [:]
            if (try? process.run()) != nil {
                let data = output.fileHandleForReading.readDataToEndOfFile()
                for device in devices { details[device.uid] = parse(data, uid: device.uid) }
                process.waitUntilExit()
            }
            DispatchQueue.main.async { completion(details) }
        }
    }

    /// The Bluetooth address in a Core Audio UID, which looks like "AA-BB-CC-DD-EE-FF:output".
    static func address(_ uid: String) -> String? {
        let parts = (uid.split(separator: ":").first ?? "").split(separator: "-")
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }) else { return nil }
        return parts.joined().lowercased()
    }

    static func parse(_ data: Data, uid: String) -> BluetoothDetails {
        func hex(_ text: String) -> String { text.lowercased().filter(\.isHexDigit) }
        guard let address = address(uid),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return BluetoothDetails() }
        for device in controllers.flatMap({ $0["device_connected"] as? [[String: Any]] ?? [] }).flatMap(\.values) {
            guard let info = device as? [String: Any], hex(info["device_address"] as? String ?? "") == address else { continue }
            // The emptier earbud decides how long the pair lasts.
            let levels = ["device_batteryLevelMain", "device_batteryLevelLeft", "device_batteryLevelRight"]
                .compactMap { (info[$0] as? String).flatMap { Int($0.filter(\.isNumber)) } }
                .filter { (1...100).contains($0) }
            return BluetoothDetails(battery: levels.min(), isSpeaker: info["device_minorType"] as? String == "Speaker")
        }
        return BluetoothDetails()
    }
}
