import Foundation

/// Splits a byte stream into lines; chunks may end anywhere.
struct LineBuffer {
    private var pending = Data()

    mutating func append(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk[...]
        while let newline = rest.firstIndex(of: 0x0A) {
            pending.append(rest[rest.startIndex..<newline])
            lines.append(pending)
            pending = Data()
            rest = rest[(newline + 1)...]
        }
        pending.append(rest)
        return lines
    }
}

/// The merged state of the adapter's `stream` output.
struct AdapterState {
    private(set) var values: [String: Any] = [:]
    /// Decoded `artworkData`; arrives with the track or in a later line.
    private(set) var artworkData: Data?

    /// Applies one line. Returns false for anything that isn't a data message.
    mutating func apply(line: Data) -> Bool {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              message["type"] as? String == "data",
              let payload = message["payload"] as? [String: Any]
        else { return false }
        let isDiff = message["diff"] as? Bool ?? false
        if !isDiff { values = [:]; artworkData = nil }
        for (key, value) in payload {
            if key == "artworkData" {
                artworkData = (value as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
            } else {
                values[key] = value is NSNull ? nil : value
            }
        }
        return true
    }

    /// nil when nothing is playing. Expects the stream's `--micros` keys.
    func nowPlaying(receivedAt: Date = Date()) -> NowPlaying? {
        guard let title = values["title"] as? String, !title.isEmpty else { return nil }
        let bundleID = values["parentApplicationBundleIdentifier"] as? String
            ?? values["bundleIdentifier"] as? String ?? ""
        let isPlaying = values["playing"] as? Bool ?? false
        func seconds(_ key: String) -> TimeInterval? {
            (values[key] as? NSNumber).map { $0.doubleValue / 1_000_000 }
        }

        var state = NowPlaying(
            app: PlayerApp(bundleID: bundleID),
            title: title,
            artist: values["artist"] as? String ?? "",
            album: values["album"] as? String ?? "",
            isPlaying: isPlaying,
            duration: max(0, seconds("durationMicros") ?? 0),
            position: max(0, seconds("elapsedTimeMicros") ?? 0),
            positionDate: seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? receivedAt,
            artworkURL: nil)
        state.playbackRate = (values["playbackRate"] as? NSNumber)?.doubleValue ?? 1

        // No list, or an empty one, means the player didn't say: allow everything.
        let commands = values["supportedCommands"] as? [[String: Any]] ?? []
        func supports(_ ids: Int...) -> Bool {
            commands.isEmpty || commands.contains {
                ids.contains($0["id"] as? Int ?? -1) && $0["enabled"] as? Bool != false
            }
        }
        let prohibitsSkip = values["prohibitsSkip"] as? Bool ?? false
        state.canPlayPause = supports(0, 1, 2)
        state.canSkipNext = !prohibitsSkip && supports(4)
        state.canSkipPrevious = !prohibitsSkip && supports(5)
        return state
    }
}

/// Runs the bundled mediaremote-adapter: `/usr/bin/perl` may use the private
/// MediaRemote framework, so it loads our helper framework and prints what
/// macOS reports as playing. The framework is bundled, never linked.
///
/// Main thread only, except the output parsing. If Eave dies without calling
/// `stop()`, the child gets SIGPIPE on its next write and exits.
final class MediaRemoteStream {
    private let script: URL
    private let framework: URL
    private let retryDelays: [TimeInterval]

    /// Called on the main thread.
    var onChange: ((NowPlaying?, Data?) -> Void)?
    /// The stream kept failing and was given up on.
    var onFailure: (() -> Void)?

    private(set) var process: Process?
    private var failures = 0
    private var retry: DispatchWorkItem?

    init(script: URL, framework: URL, retryDelays: [TimeInterval] = [1, 5, 15]) {
        self.script = script
        self.framework = framework
        self.retryDelays = retryDelays
    }

    /// nil when the app bundle has no adapter (e.g. a bare `swift build` run).
    static func bundled() -> MediaRemoteStream? {
        guard let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: framework.appendingPathComponent("MediaRemoteAdapter").path)
        else { return nil }
        return MediaRemoteStream(script: script, framework: framework)
    }

    func start() {
        let process = makeProcess(["stream", "--micros", "--debounce=100"])
        let pipe = Pipe()
        process.standardOutput = pipe
        var buffer = LineBuffer()
        var state = AdapterState()
        // The handler runs serially on a background queue and owns both values.
        pipe.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil // end of file
                return
            }
            var changed = false
            for line in buffer.append(chunk) where state.apply(line: line) { changed = true }
            guard changed else { return }
            let now = state.nowPlaying()
            let artwork = state.artworkData
            DispatchQueue.main.async {
                guard let self, let process, self.process === process else { return }
                self.onChange?(now, artwork)
            }
        }
        let started = Date()
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { self?.ended(ended, after: Date().timeIntervalSince(started)) }
        }
        self.process = process
        do {
            try process.run()
        } catch {
            ended(process, after: 0)
        }
    }

    func stop() {
        retry?.cancel()
        let running = process
        process = nil
        if running?.isRunning == true { running?.terminate() }
    }

    private func ended(_ ended: Process, after lifetime: TimeInterval) {
        guard process === ended else { return } // stopped on purpose
        process = nil
        if lifetime > 60 { failures = 0 }
        // Asking a process that never launched for its status raises an exception.
        // Only the status: the adapter's stderr can contain media titles.
        DiagnosticsLog.write("media adapter exited (\(ended.processIdentifier == 0 || ended.isRunning ? -1 : ended.terminationStatus))")
        guard failures < retryDelays.count else {
            onFailure?()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.start() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelays[failures], execute: work)
        failures += 1
    }

    // MARK: - Commands

    /// Command ids from MediaRemote.
    enum Command: Int {
        case togglePlayPause = 2, next = 4, previous = 5
    }

    /// Blocks until the command is delivered; call off the main thread.
    /// `--force`: unsupported controls are already disabled in the UI.
    func send(_ command: Command) {
        run(["send", "--force", String(command.rawValue)])
    }

    func seek(to seconds: TimeInterval) {
        run(["seek", String(Int(seconds * 1_000_000))])
    }

    private func run(_ arguments: [String]) {
        let process = makeProcess(arguments)
        process.standardOutput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        // A stuck command must not block the ones after it.
        let timeout = DispatchWorkItem { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        process.waitUntilExit()
        timeout.cancel()
    }

    private func makeProcess(_ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}
