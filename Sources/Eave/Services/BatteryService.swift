import Foundation
import IOKit.ps

/// Reads the internal battery through IOKit and updates on every power-source change.
final class BatteryService: ObservableObject {
    @Published private(set) var level: Int = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isPluggedIn = false
    @Published private(set) var hasBattery = false

    private var runLoopSource: CFRunLoopSource?

    init() {
        update()

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
            service.update()
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
    }

    private var isPreview = false

    /// Fixed values for `--snapshot`, so screenshots don't depend on the machine.
    func setPreview(level: Int, isCharging: Bool) {
        isPreview = true
        hasBattery = true
        self.level = level
        self.isCharging = isCharging
        isPluggedIn = isCharging
    }

    func update() {
        guard !isPreview else { return }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                .takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let newLevel = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current

            if !hasBattery { hasBattery = true }
            if level != newLevel { level = newLevel }
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            if isCharging != charging { isCharging = charging }
            let pluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if isPluggedIn != pluggedIn { isPluggedIn = pluggedIn }
            return
        }
    }
}
