import AppKit
import os

enum PlayerApp: String, CaseIterable {
    case spotify = "Spotify"
    case music = "Music"

    var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .music: return "com.apple.Music"
        }
    }

    var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .music: return "Apple Music"
        }
    }

    /// Internal so `--snapshot` can seed a flattened icon.
    static var iconCache: [String: NSImage] = [:]

    /// The app's own icon, looked up once per player.
    var icon: NSImage? {
        if let cached = Self.iconCache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        Self.iconCache[bundleID] = image
        return image
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

struct NowPlaying: Equatable {
    var app: PlayerApp
    var title: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var duration: TimeInterval
    var position: TimeInterval
    /// When `position` was read, so the UI can interpolate the progress bar.
    var positionDate: Date
    var artworkURL: URL?

    var trackKey: String { "\(app.rawValue)|\(title)|\(artist)|\(album)" }

    func currentPosition(at date: Date = Date()) -> TimeInterval {
        guard isPlaying else { return position }
        return min(duration, position + date.timeIntervalSince(positionDate))
    }
}

/// Reads now-playing info from Music and Spotify over AppleScript.
///
/// Recent macOS versions block the private MediaRemote framework for third-party
/// apps, so we talk to the players directly. Scripts only run while the player
/// is already running, so Eave never launches a player by itself.
/// The first use triggers the system "Eave wants to control …" prompt.
final class MediaService: NSObject, ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    /// Tones from the current cover, for the equalizer. Empty means greyscale
    /// or no cover. Kept while a new cover loads, so the bars don't flash white.
    @Published private(set) var artworkColors: [NSColor] = []

    private let queue = DispatchQueue(label: "com.eave.media", qos: .userInitiated)
    private var pollTimer: Timer?
    private var artworkKey: String?
    private var scripts: [String: NSAppleScript] = [:] // accessed only on `queue`

    /// The last seek the user asked for. Player reads that started before the
    /// seek landed would report the old position; while this is set, those
    /// stale positions are ignored so the bar doesn't jump back and forth.
    private var pendingSeek: (target: TimeInterval, date: Date, trackKey: String)?
    private var seekCounter = 0
    /// Id of the newest seek, read on `queue` so superseded seeks are skipped.
    private let latestSeekID = OSAllocatedUnfairLock(initialState: 0)

    override init() {
        super.init()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(playerChanged),
                           name: NSNotification.Name("com.apple.Music.playerInfo"), object: nil)
        center.addObserver(self, selector: #selector(playerChanged),
                           name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil)

        // Players starting or quitting.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(appLaunchedOrQuit(_:)), name: name, object: nil)
        }

        schedulePolling()
        refresh()
    }

    /// True while the media player is on screen. AppleScript calls are not free,
    /// so the player is only polled (for the position) while you can see it;
    /// otherwise the players' own change notifications keep the state current.
    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            if isVisible { refresh() }
            schedulePolling()
        }
    }

    private func schedulePolling() {
        pollTimer?.invalidate()
        // Visible: keep the progress bar honest. Hidden: a slow safety net in case
        // a notification was missed.
        let timer = Timer(timeInterval: isVisible ? 2 : 30, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = isVisible ? 0.2 : 5
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    @objc private func appLaunchedOrQuit(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let id = app?.bundleIdentifier, PlayerApp.allCases.contains(where: { $0.bundleID == id }) else { return }
        refresh()
    }

    /// Injects a fixed state (used by `--snapshot` rendering) and stops polling.
    func setPreviewState(_ state: NowPlaying, artwork: NSImage?) {
        pollTimer?.invalidate()
        DistributedNotificationCenter.default().removeObserver(self)
        nowPlaying = state
        artworkKey = state.trackKey
        self.artwork = artwork
        artworkColors = artwork.map(ArtworkPalette.colors(from:)) ?? []
    }

    @objc private func playerChanged() {
        refresh()
    }

    // MARK: - Controls

    func playPause() { send("playpause") }
    func nextTrack() { send("next track") }
    func previousTrack() { send("previous track") }

    /// Jumps the current track to `seconds`. Updates the UI right away, then
    /// re-reads the player to confirm.
    func seek(to seconds: TimeInterval) {
        guard var now = nowPlaying, now.duration > 0 else { return }
        let target = min(max(0, seconds), now.duration)
        now.position = target
        now.positionDate = Date()
        nowPlaying = now
        pendingSeek = (target, Date(), now.trackKey)

        seekCounter += 1
        let id = seekCounter
        latestSeekID.withLock { $0 = id }

        let app = now.app
        // `String(format:)` always uses "." as the decimal separator, as AppleScript expects.
        let source = "tell application \"\(app.rawValue)\" to set player position to \(String(format: "%.2f", target))"
        queue.async { [weak self] in
            guard let self else { return }
            // Rapid clicks: only the newest seek is sent, older queued ones are dropped.
            guard self.latestSeekID.withLock({ $0 }) == id else { return }
            _ = self.run(source, cache: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.refresh() }
        }
    }

    func openPlayer() {
        guard let app = nowPlaying?.app,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func send(_ command: String) {
        guard let app = nowPlaying?.app else { return }
        // Optimistic UI for play/pause.
        if command == "playpause", var now = nowPlaying {
            now.position = now.currentPosition()
            now.positionDate = Date()
            now.isPlaying.toggle()
            nowPlaying = now
        }
        queue.async { [weak self] in
            _ = self?.run("tell application \"\(app.rawValue)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.refresh() }
        }
    }

    // MARK: - Reading state

    func refresh() {
        let running = PlayerApp.allCases.filter(\.isRunning)
        guard !running.isEmpty else {
            if nowPlaying != nil { nowPlaying = nil; artwork = nil; artworkColors = []; artworkKey = nil }
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            let states = running.compactMap { self.read($0) }
            // Prefer a player that is actually playing.
            let best = states.first(where: \.isPlaying) ?? states.first
            DispatchQueue.main.async { self.apply(best) }
        }
    }

    private func apply(_ incoming: NowPlaying?) {
        let state = reconcileWithPendingSeek(incoming)
        if nowPlaying != state { nowPlaying = state }
        guard let state else {
            artwork = nil
            artworkColors = []
            artworkKey = nil
            return
        }
        guard state.trackKey != artworkKey else { return }
        artworkKey = state.trackKey
        artwork = nil
        loadArtwork(for: state)
    }

    /// While a seek is in flight, keeps the position the user picked unless the
    /// player already reports it (within 1.5 s) or 3 s have passed.
    private func reconcileWithPendingSeek(_ incoming: NowPlaying?) -> NowPlaying? {
        guard let pending = pendingSeek else { return incoming }
        guard var state = incoming, state.trackKey == pending.trackKey else {
            pendingSeek = nil // track changed or player gone
            return incoming
        }
        let elapsed = Date().timeIntervalSince(pending.date)
        let expected = min(state.duration, pending.target + (state.isPlaying ? elapsed : 0))
        if abs(state.position - expected) <= 1.5 || elapsed > 3 {
            pendingSeek = nil
            return state
        }
        state.position = expected
        state.positionDate = Date()
        return state
    }

    private func read(_ app: PlayerApp) -> NowPlaying? {
        let durationExpr = app == .spotify ? "(duration of t) / 1000" : "duration of t"
        let artworkExpr = app == .spotify ? "artwork url of t" : "\"\""
        let source = """
        tell application "\(app.rawValue)"
            if player state is stopped then return {"stopped"}
            set t to current track
            return {(player state as string), name of t, artist of t, album of t, \(durationExpr), player position, \(artworkExpr)}
        end tell
        """
        guard let result = run(source), result.numberOfItems >= 7,
              let stateString = result.atIndex(1)?.stringValue
        else { return nil }

        return NowPlaying(
            app: app,
            title: result.atIndex(2)?.stringValue ?? "",
            artist: result.atIndex(3)?.stringValue ?? "",
            album: result.atIndex(4)?.stringValue ?? "",
            isPlaying: stateString == "playing",
            duration: result.atIndex(5)?.doubleValue ?? 0,
            position: result.atIndex(6)?.doubleValue ?? 0,
            positionDate: Date(),
            artworkURL: (result.atIndex(7)?.stringValue).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        )
    }

    // MARK: - Artwork

    /// Recently shown covers, so going back to a track doesn't fetch again.
    private var artworkCache: [String: NSImage] = [:]
    private var artworkCacheOrder: [String] = []

    /// Finds the cover for a track, trying each source in turn:
    /// 1. the URL Spotify gives us,
    /// 2. Music's own artwork (`raw data`, then `data`), retried a few times
    ///    because streamed tracks often get their cover a moment after they start,
    /// 3. Apple's public iTunes Search API, by artist and album (or title).
    private func loadArtwork(for state: NowPlaying) {
        let key = state.trackKey
        if let cached = artworkCache[key] {
            artwork = cached
            if let colors = colorCache[key] {
                publishColors(colors)
            } else {
                updateColors(for: cached, key: key)
            }
            return
        }
        let finish: (NSImage?, String) -> Void = { [weak self] image, source in
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                DiagnosticsLog.write("artwork \(state.app.rawValue): \(image == nil ? "none (\(source))" : "from \(source)")")
                guard let image else {
                    self.publishColors([])
                    return
                }
                self.artwork = image
                self.remember(image, for: key)
                self.updateColors(for: image, key: key)
            }
        }

        if let url = state.artworkURL {
            Self.fetchImage(url) { [weak self] image in
                if let image { finish(image, "spotify url") } else { self?.searchArtwork(for: state, finish: finish) }
            }
        } else if state.app == .music {
            readMusicArtwork(for: state, attempt: 0, finish: finish)
        } else {
            searchArtwork(for: state, finish: finish)
        }
    }

    private static let artworkRetryDelays: [TimeInterval] = [0.8, 2]

    private func readMusicArtwork(for state: NowPlaying, attempt: Int,
                                  finish: @escaping (NSImage?, String) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            // `raw data` is the original JPEG/PNG; `data` is a fallback some tracks need.
            let source = """
            tell application "Music"
                tell current track
                    if (count of artworks) = 0 then return ""
                    try
                        return raw data of artwork 1
                    on error
                        return data of artwork 1
                    end try
                end tell
            end tell
            """
            let data = self.run(source)?.data
            if let data, !data.isEmpty, let image = NSImage(data: data) {
                finish(image, "music")
                return
            }
            DispatchQueue.main.async {
                // Still the same track? Try again shortly, then fall back to search.
                guard self.artworkKey == state.trackKey else { return }
                if attempt < Self.artworkRetryDelays.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.artworkRetryDelays[attempt]) {
                        guard self.artworkKey == state.trackKey else { return }
                        self.readMusicArtwork(for: state, attempt: attempt + 1, finish: finish)
                    }
                } else {
                    self.searchArtwork(for: state, finish: finish)
                }
            }
        }
    }

    /// Looks the cover up in Apple's public iTunes catalog API (no account or
    /// key needed). Sends only the artist, title and album, to Apple.
    private func searchArtwork(for state: NowPlaying, finish: @escaping (NSImage?, String) -> Void) {
        Task.detached(priority: .utility) {
            let (image, source) = await ArtworkSearch.find(for: state)
            finish(image, source)
        }
    }

    private static func fetchImage(_ url: URL, completion: @escaping (NSImage?) -> Void) {
        URLSession.shared.dataTask(with: url) { data, response, _ in
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            completion(ok ? data.flatMap(NSImage.init(data:)) : nil)
        }.resume()
    }

    /// Colors per track, evicted together with `artworkCache`.
    private var colorCache: [String: [NSColor]] = [:]

    /// Computes the palette off the main thread, then publishes it unless the
    /// track has changed in the meantime.
    private func updateColors(for image: NSImage, key: String) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let colors = ArtworkPalette.colors(from: image)
            DispatchQueue.main.async {
                guard let self else { return }
                self.colorCache[key] = colors
                guard self.artworkKey == key else { return }
                self.publishColors(colors)
            }
        }
    }

    private func publishColors(_ colors: [NSColor]) {
        if artworkColors != colors { artworkColors = colors }
    }

    private func remember(_ image: NSImage, for key: String) {
        artworkCache[key] = image
        artworkCacheOrder.removeAll { $0 == key }
        artworkCacheOrder.append(key)
        if artworkCacheOrder.count > 20 {
            let evicted = artworkCacheOrder.removeFirst()
            artworkCache[evicted] = nil
            colorCache[evicted] = nil
        }
    }

    /// Runs AppleScript. Must be called on `queue`. Compiled scripts are cached
    /// unless `cache` is false (for one-off sources such as a seek target).
    private func run(_ source: String, cache: Bool = true) -> NSAppleEventDescriptor? {
        let script: NSAppleScript
        if let cached = scripts[source] {
            script = cached
        } else {
            guard let fresh = NSAppleScript(source: source) else { return nil }
            if cache { scripts[source] = fresh }
            script = fresh
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
