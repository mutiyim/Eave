import AppKit

/// A single countdown timer. Time is derived from an end date, so it stays
/// accurate even if the run loop is busy or the Mac sleeps briefly.
final class TimerService: ObservableObject {
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var isRunning = false

    var onFinish: (() -> Void)?

    private var endDate: Date?
    private var ticker: Timer?

    var isActive: Bool { total > 0 }
    /// Fraction left at `date`, finer than the once-a-second `remaining`.
    func progress(at date: Date) -> Double {
        guard total > 0 else { return 0 }
        let left = endDate?.timeIntervalSince(date) ?? remaining
        return min(max(left / total, 0), 1)
    }

    func start(minutes: Double) {
        total = minutes * 60
        remaining = total
        resume()
    }

    func add(seconds: TimeInterval) {
        guard isActive else {
            start(minutes: seconds / 60)
            return
        }
        total += seconds
        remaining += seconds
        endDate = endDate?.addingTimeInterval(seconds)
    }

    func resume() {
        guard remaining > 0 else { return }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        startTicker()
    }

    func pause() {
        tick()
        // Keep the exact time left, so the ring doesn't jump on pause or resume.
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        isRunning = false
    }

    func toggle() {
        isRunning ? pause() : resume()
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        isRunning = false
        total = 0
        remaining = 0
    }

    private func startTicker() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard let endDate else { return }
        let left = max(0, endDate.timeIntervalSinceNow)
        // Publish only when the visible second changes.
        if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) { remaining = left }
        if left <= 0 {
            stop()
            NSSound(named: "Glass")?.play()
            onFinish?()
        }
    }
}

/// The lengths the Timer tab steps through: fine steps for short timers, coarse for long.
enum TimerLength {
    static let range = 1...180
    static let initial = 15

    static func clamp(_ minutes: Int) -> Int { min(max(minutes, range.lowerBound), range.upperBound) }

    static func longer(than minutes: Int) -> Int {
        clamp(minutes + (minutes < 10 ? 1 : minutes < 60 ? 5 : 15))
    }

    static func shorter(than minutes: Int) -> Int {
        clamp(minutes - (minutes <= 10 ? 1 : minutes <= 60 ? 5 : 15))
    }
}

extension TimeInterval {
    /// "4:05" or "1:04:05".
    var clockString: String {
        let s = Int(self.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
