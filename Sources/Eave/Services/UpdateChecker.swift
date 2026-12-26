import Foundation

/// A newer release, and the page it can be downloaded from.
struct AppUpdate: Equatable {
    let version: String
    let url: URL
}

/// Asks GitHub whether a newer Eave is out. Installing it is `UpdateInstaller`'s part. Pass `nil` defaults to remember nothing (used by `--snapshot`).
@MainActor
final class UpdateChecker: ObservableObject {
    typealias Fetch = (URLRequest) async throws -> (Data, URLResponse)

    static let interval: TimeInterval = 24 * 60 * 60
    static let latestRelease = URL(string: "https://api.github.com/repos/mutiyim/Eave/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/mutiyim/Eave/releases")!

    private static let lastCheckKey = "update.lastCheck"
    private static let versionKey = "update.version"
    private static let urlKey = "update.url"

    @Published private(set) var available: AppUpdate?
    /// The answer to a check the user asked for.
    @Published private(set) var status: String?
    @Published private(set) var isChecking = false

    private let defaults: UserDefaults?
    /// `nil` in a bare build, which has nothing to compare with.
    private let currentVersion: String?
    private let fetch: Fetch
    private var isAutomaticEnabled: () -> Bool = { false }
    private var ticker: Timer?

    init(defaults: UserDefaults?,
         currentVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
         fetch: @escaping Fetch = UpdateChecker.fetchOverNetwork) {
        self.defaults = defaults
        self.currentVersion = currentVersion
        self.fetch = fetch
        // Found on an earlier run, unless this is that version by now.
        if let version = defaults?.string(forKey: Self.versionKey), let currentVersion,
           Self.isNewer(version, than: currentVersion) {
            available = AppUpdate(version: version, url: Self.releasePage(for: defaults?.string(forKey: Self.urlKey)))
        }
    }

    /// Checks now if a day has passed, and looks again every hour from then on.
    func startAutomaticChecks(isEnabled: @escaping () -> Bool) {
        isAutomaticEnabled = isEnabled
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
        timer.tolerance = 5 * 60
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        checkIfDue()
    }

    /// The automatic check: silent, at most once a day, and only when switched on.
    @discardableResult
    func checkIfDue(now: Date = Date()) -> Task<Void, Never>? {
        guard isAutomaticEnabled(), currentVersion != nil,
              Self.isDue(last: defaults?.object(forKey: Self.lastCheckKey) as? Date, now: now)
        else { return nil }
        // Recorded before asking, so a failure does not ask again right away.
        defaults?.set(now, forKey: Self.lastCheckKey)
        return Task { await run(reportingStatus: false) }
    }

    /// The check the user asked for, which always answers in `status`.
    func check() async {
        defaults?.set(Date(), forKey: Self.lastCheckKey)
        await run(reportingStatus: true)
    }

    private func run(reportingStatus: Bool) async {
        if reportingStatus {
            status = nil
            isChecking = true
        }
        defer { if reportingStatus { isChecking = false } }

        var request = URLRequest(url: Self.latestRelease, timeoutInterval: 15)
        request.setValue("Eave", forHTTPHeaderField: "User-Agent")
        // Otherwise the system adds the user's languages.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")

        guard let currentVersion, let (data, response) = try? await fetch(request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = Self.parseRelease(data)
        else {
            if reportingStatus { status = String(localized: "Couldn't check for updates.") }
            return
        }

        if Self.isNewer(release.version, than: currentVersion) {
            available = release
            defaults?.set(release.version, forKey: Self.versionKey)
            defaults?.set(release.url.absoluteString, forKey: Self.urlKey)
            if reportingStatus { status = String(localized: "Version \(release.version) is available") }
        } else {
            available = nil
            defaults?.removeObject(forKey: Self.versionKey)
            defaults?.removeObject(forKey: Self.urlKey)
            if reportingStatus { status = String(localized: "Eave is up to date.") }
        }
    }

    // MARK: - Rules

    /// A date in the future means the clock was set back; don't wait for it.
    static func isDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= interval || last > now
    }

    /// "v0.3.0" or "0.10" as numbers; `nil` for anything else.
    nonisolated static func versionNumbers(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? version.dropFirst() : version[...]
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        guard var new = versionNumbers(version), var old = versionNumbers(current) else { return false }
        let count = max(new.count, old.count)
        new += Array(repeating: 0, count: count - new.count)
        old += Array(repeating: 0, count: count - old.count)
        return old.lexicographicallyPrecedes(new)
    }

    static func parseRelease(_ data: Data) -> AppUpdate? {
        guard let release = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = release["tag_name"] as? String, versionNumbers(tag) != nil
        else { return nil }
        return AppUpdate(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
                         url: releasePage(for: release["html_url"] as? String))
    }

    /// Only a page of Eave's own repository is opened. "..", "%" and "\" could
    /// lead a browser out of it.
    static func releasePage(for string: String?) -> URL {
        guard let string, string.hasPrefix("https://github.com/mutiyim/Eave/"),
              !string.contains(".."), !string.contains("%"), !string.contains("\\"),
              let url = URL(string: string)
        else { return releasesPage }
        return url
    }

    private static func fetchOverNetwork(_ request: URLRequest) async throws -> (Data, URLResponse) {
        // Ephemeral: no cookies or cache on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }
}
