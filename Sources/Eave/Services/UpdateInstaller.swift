import AppKit
import Security

enum UpdateError: Error, Equatable {
    case download, tooLarge, unpack, notAnApp, signature, version, system, replace
}

/// Downloads a newer release, makes sure it really is Eave's, and puts it in place
/// of the running copy when nobody would notice.
///
/// The signature decides: only an app signed with Eave's own release certificate is
/// installed, whatever GitHub or the network delivers.
@MainActor
final class UpdateInstaller: ObservableObject {
    /// Hash of scripts/release-cert.pem. The key for it never leaves the maintainer's Mac.
    nonisolated static let certificateHash = "7ffd51f5eedc22994fa8e57587cc52f796789f5d"
    nonisolated static let requirement = "identifier \"io.github.mutiyim.eave\" and certificate leaf = H\"\(certificateHash)\""
    nonisolated private static let sizeLimit: Int64 = 200_000_000
    /// How long keyboard and mouse must have rested.
    nonisolated static let idleTime: TimeInterval = 120

    private static let installedKey = "update.installed"
    private static let failedKey = "update.failed"

    /// Checked and waiting for a quiet moment.
    @Published private(set) var ready: AppUpdate?
    @Published private(set) var isPreparing = false
    /// False for copies that can't be replaced: built by yourself, or opened from the disk image.
    @Published private(set) var canInstall = false

    /// True while a restart would interrupt nothing in Eave.
    var isQuiet: () -> Bool = { false }

    private let app = Bundle.main.bundleURL
    private let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let defaults: UserDefaults
    private var staged: URL?
    private var isAutomatic = false
    private var ticker: Timer?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Returns the version if this is the first run after an update.
    func start() async -> String? {
        let app = app
        canInstall = await Task.detached { Self.isReplaceable(app) }.value
        guard let version = defaults.string(forKey: Self.installedKey) else { return nil }
        defaults.removeObject(forKey: Self.installedKey)
        if version == currentVersion { return version }
        // It didn't take. Trying again every day would restart Eave for nothing.
        defaults.set(version, forKey: Self.failedKey)
        DiagnosticsLog.write("update: \(version) was installed but \(currentVersion) runs")
        return nil
    }

    /// Called with every finding of the update check, and when the setting changes.
    func consider(_ update: AppUpdate?, isAutomatic: Bool) {
        self.isAutomatic = isAutomatic
        if update == nil || (ready != nil && ready != update) { discard() }
        guard isAutomatic, let update, defaults.string(forKey: Self.failedKey) != update.version else { return }
        Task { _ = await prepare(update) }
    }

    /// Downloads and checks the update. True once it is ready to be put in place.
    func prepare(_ update: AppUpdate) async -> Bool {
        if ready == update { return true }
        guard canInstall, !isPreparing else { return false }
        isPreparing = true
        defer { isPreparing = false }
        let app = app, currentVersion = currentVersion
        do {
            staged = try await Task.detached(priority: .utility) {
                try await Self.stage(update, replacing: app, currentVersion: currentVersion)
            }.value
            ready = update
            DiagnosticsLog.write("update: \(update.version) is ready")
            startWaiting()
            return true
        } catch {
            DiagnosticsLog.write("update: \(update.version) not prepared: \(error)")
            return false
        }
    }

    /// Replaces this copy and starts the new one.
    func installAndRestart() {
        guard putInPlace() else { return }
        let script = "for i in $(seq 100); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.2; done; exec /usr/bin/open -g \"$2\""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "eave", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        do { try process.run() } catch { DiagnosticsLog.write("update: no restart: \(error)") }
        NSApp.terminate(nil)
    }

    /// Quitting is a quiet moment as well; the next launch is then the new version.
    func installOnQuit() {
        if isAutomatic { _ = putInPlace() }
    }

    // MARK: - Waiting

    private func startWaiting() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.installIfQuiet() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func installIfQuiet() {
        guard isAutomatic, ready != nil, isQuiet(), Self.secondsIdle >= Self.idleTime else { return }
        installAndRestart()
    }

    private static var secondsIdle: TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    private func discard() {
        ticker?.invalidate()
        ticker = nil
        if let staged { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
        staged = nil
        ready = nil
    }

    // MARK: - Replacing

    private func putInPlace() -> Bool {
        guard let staged, let ready else { return false }
        defer { discard() } // after the swap this holds the old copy
        do {
            try Self.swap(staged, app)
            do {
                try Self.verify(app, version: ready.version)
            } catch {
                try Self.swap(staged, app)
                throw error
            }
            defaults.set(ready.version, forKey: Self.installedKey)
            DiagnosticsLog.write("update: \(currentVersion) replaced by \(ready.version)")
            return true
        } catch {
            defaults.set(ready.version, forKey: Self.failedKey)
            DiagnosticsLog.write("update: \(ready.version) not installed: \(error)")
            return false
        }
    }

    /// Exchanges two items in one step, so there is never a moment without an app.
    nonisolated static func swap(_ first: URL, _ second: URL) throws {
        guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else {
            DiagnosticsLog.write("update: swap failed, errno \(errno)")
            throw UpdateError.replace
        }
    }

    /// Only a released copy may replace itself: with any other signature the user would
    /// lose permissions, or a build of their own.
    nonisolated static func isReplaceable(_ app: URL) -> Bool {
        app.pathExtension == "app" && !app.path.contains("/AppTranslocation/") && !app.path.hasPrefix("/Volumes/")
            && FileManager.default.isWritableFile(atPath: app.path)
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
            && isSigned(app)
    }

    // MARK: - Downloading and checking

    nonisolated static func downloadURL(for version: String) -> URL? {
        guard UpdateChecker.versionNumbers(version) != nil, !version.hasPrefix("v") else { return nil }
        return URL(string: "https://github.com/mutiyim/Eave/releases/download/v\(version)/Eave-\(version).dmg")
    }

    /// Leaves the checked app in a folder of its own, on the same disk as the installed one.
    nonisolated private static func stage(_ update: AppUpdate, replacing app: URL, currentVersion: String) async throws -> URL {
        guard let url = downloadURL(for: update.version), UpdateChecker.isNewer(update.version, than: currentVersion) else {
            throw UpdateError.version
        }
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("Eave-update-\(UUID().uuidString)")
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let image = work.appendingPathComponent("Eave.dmg")
        try await download(url, to: image)

        let mount = work.appendingPathComponent("mount")
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", image.path, "-mountpoint", mount.path, "-nobrowse", "-readonly", "-noautoopen", "-quiet"])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force", "-quiet"]) }

        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let copy = folder.appendingPathComponent("Eave.app")
        do {
            try run("/usr/bin/ditto", [mount.appendingPathComponent("Eave.app").path, copy.path])
            // The copy is what gets installed, so the copy is what gets checked.
            try verify(copy, version: update.version)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
        return copy
    }

    nonisolated private static func download(_ url: URL, to file: URL) async throws {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("Eave", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (temporary, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
        let size = try FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? Int64 ?? 0
        guard size <= sizeLimit else { throw UpdateError.tooLarge }
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    nonisolated static func verify(_ app: URL, version: String) throws {
        let values = try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw UpdateError.notAnApp }
        guard isSigned(app) else { throw UpdateError.signature }
        // Read after the check, which covers this file too.
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleShortVersionString"] as? String == version else { throw UpdateError.version }
        guard runs(minimumSystem: info["LSMinimumSystemVersion"] as? String) else { throw UpdateError.system }
    }

    /// Whole and unchanged, and signed with Eave's release certificate.
    nonisolated static func isSigned(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess
    }

    nonisolated static func runs(minimumSystem: String?, on system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        guard let minimumSystem, let numbers = UpdateChecker.versionNumbers(minimumSystem) else { return false }
        return !numbers.isEmpty
            && !UpdateChecker.isNewer(minimumSystem, than: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.unpack }
    }

    /// Fixed state for `--snapshot`.
    func setPreview(ready: AppUpdate?) {
        canInstall = true
        self.ready = ready
    }
}
