import Foundation

/// Counts up. Time is derived from a start date, so it stays right even if the run loop is busy.
final class Stopwatch: ObservableObject {
    /// Whole seconds, published once a second.
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var isRunning = false
    @Published private(set) var isActive = false

    private var before: TimeInterval = 0
    private var startDate: Date?
    private var ticker: Timer?

    func elapsed(at date: Date) -> TimeInterval {
        before + (startDate.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    func toggle() { isRunning ? pause() : start() }

    func start(at date: Date = Date()) {
        guard !isRunning else { return }
        startDate = date
        isRunning = true
        isActive = true
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func pause(at date: Date = Date()) {
        before = elapsed(at: date)
        halt()
        tick()
    }

    func reset() {
        before = 0
        halt()
        elapsed = 0
        isActive = false
    }

    private func halt() {
        ticker?.invalidate()
        ticker = nil
        startDate = nil
        isRunning = false
    }

    private func tick() {
        let seconds = elapsed(at: Date()).rounded(.down)
        if seconds != elapsed { elapsed = seconds }
    }
}
