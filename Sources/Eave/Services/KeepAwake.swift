import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac and its display from sleeping on their own. Closing the lid or
/// choosing Sleep still works, and macOS drops the request if Eave goes away.
final class KeepAwake: ObservableObject {
    enum Length: Equatable, CaseIterable {
        case hour, twoHours, endless

        var seconds: TimeInterval? {
            switch self {
            case .hour: return 3600
            case .twoHours: return 7200
            case .endless: return nil
            }
        }
    }

    /// At this charge, without the charger, sleep matters more.
    static let lowBattery = 10

    @Published private(set) var length: Length?
    @Published private(set) var endDate: Date?
    /// It ended by itself: time was up, or the battery got low.
    var onEnd: ((_ isBatteryLow: Bool) -> Void)?

    var isOn: Bool { length != nil }

    private var assertion = IOPMAssertionID(0)
    private var timer: Timer?

    func start(_ length: Length) {
        stop()
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Eave keeps this Mac awake" as CFString, &assertion) == kIOReturnSuccess else {
            DiagnosticsLog.write("keep awake: refused")
            return
        }
        self.length = length
        guard let seconds = length.seconds else { return }
        let end = Date().addingTimeInterval(seconds)
        endDate = end
        // By date, so time spent asleep with the lid closed counts too.
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.end(isBatteryLow: false) }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        guard isOn else { return }
        timer?.invalidate()
        timer = nil
        IOPMAssertionRelease(assertion)
        length = nil
        endDate = nil
    }

    func batteryChanged(level: Int, isPluggedIn: Bool) {
        if isOn, !isPluggedIn, level <= Self.lowBattery { end(isBatteryLow: true) }
    }

    private func end(isBatteryLow: Bool) {
        stop()
        onEnd?(isBatteryLow)
    }

    /// Fixed state for `--snapshot`.
    func setPreview(_ length: Length?, until end: Date? = nil) {
        self.length = length
        endDate = end
    }
}
