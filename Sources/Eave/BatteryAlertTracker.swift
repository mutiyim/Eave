import Foundation

/// Turns battery readings into short island alerts: charger in, charger out,
/// and one warning each time the level drops below `lowThreshold`.
struct BatteryAlertTracker {
    static let lowThreshold = 20

    private var wasPluggedIn: Bool?
    /// True while a new low-battery warning may fire.
    private var armed = true

    /// Feed every reading. The first one only records state.
    mutating func observe(level: Int, isPluggedIn: Bool) -> TransientEvent? {
        let isLow = !isPluggedIn && level < Self.lowThreshold
        guard let was = wasPluggedIn else {
            wasPluggedIn = isPluggedIn
            armed = !isLow // already low at launch: no alert
            return nil
        }
        wasPluggedIn = isPluggedIn

        if isPluggedIn || level >= Self.lowThreshold { armed = true }

        if isPluggedIn != was {
            return isPluggedIn ? .charging(level: level) : .unplugged(level: level)
        }
        if isLow && armed {
            armed = false
            return .lowBattery(level: level)
        }
        return nil
    }
}
