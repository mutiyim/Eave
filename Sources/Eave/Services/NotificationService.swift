import AppKit
import ApplicationServices

struct NotificationItem: Identifiable, Equatable {
    let id = UUID()
    let appName: String?
    let bundleID: String?
    /// macOS's own id for this notification, when the banner carries one.
    var bannerID: String?
    let icon: NSImage?
    let title: String
    let body: String
    let date: Date
    /// The system banner element, used to "click" it while it is still on screen.
    let element: AXUIElement?

    /// What stands next to the title in the closed island.
    var compactBody: String { body.isEmpty ? (appName ?? "") : body }

    static func == (lhs: NotificationItem, rhs: NotificationItem) -> Bool { lhs.id == rhs.id }
}

/// Mirrors macOS notification banners into the notch.
///
/// There is no public API for reading other apps' notifications, so this reads
/// the banners that Notification Center puts on screen through the Accessibility
/// API. That needs the Accessibility permission, and the banner layout can change
/// between macOS versions, so the parser is deliberately forgiving.
final class NotificationService: ObservableObject {
    /// How long a new notification stays in the compact island.
    static let displayDuration: TimeInterval = 6

    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published private(set) var history: [NotificationItem] = []
    @Published private(set) var active: NotificationItem?

    private static let notificationCenterID = "com.apple.notificationcenterui"
    private let queue = DispatchQueue(label: "com.eave.notifications", qos: .utility)
    private var timer: Timer?
    private var activeWork: DispatchWorkItem?
    /// Accessed only on `queue`.
    private var seen = SeenBanners()
    /// Bundle ids whose notifications stay out of the island.
    private var muted: Set<String> = []
    private var primed = false
    private var isPreview = false
    // Diagnostics (on `queue`): last logged summary and last automatic dump.
    private var lastSummary = ""
    private var lastAutoDump = Date.distantPast

    /// Tests pass `polls: false` to stay away from the real Notification Center.
    init(polls: Bool = true) {
        guard polls else { return }
        if !CommandLine.arguments.contains("--snapshot") {
            DiagnosticsLog.write("started trusted=\(isTrusted)")
        }
        // Banners stay up for ~5 s, so once a second is enough to catch them.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Permission

    func requestAccess() {
        // Shows the system dialog that leads to Privacy & Security > Accessibility.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Actions

    func open(_ item: NotificationItem) {
        // Pressing the live banner runs its default action (opens the conversation, mail…).
        if let element = item.element, AXUIElementPerformAction(element, kAXPressAction as CFString) == .success {
            return
        }
        if let bundleID = item.bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    /// Keeps these apps out of the island and drops what is already listed from them.
    /// macOS still shows their banners.
    func setMuted(_ bundleIDs: Set<String>) {
        muted = bundleIDs
        if history.contains(where: isMuted) { history.removeAll(where: isMuted) }
        if let active, isMuted(active) { dismissActive() }
    }

    private func isMuted(_ item: NotificationItem) -> Bool {
        item.bundleID.map(muted.contains) ?? false
    }

    func clearHistory() {
        history.removeAll()
        dismissActive()
    }

    func dismissActive() {
        activeWork?.cancel()
        active = nil
    }

    // MARK: - Polling

    private func tick() {
        guard !isPreview else { return }
        let trusted = AXIsProcessTrusted()
        if trusted != isTrusted {
            isTrusted = trusted
            DiagnosticsLog.write("accessibility trusted: \(trusted)")
        }
        guard trusted, let pid = notificationCenterPID() else { return }

        queue.async { [weak self] in
            guard let self else { return }
            let (found, summary) = Self.readBanners(pid: pid)
            let now = Date()
            if summary != self.lastSummary {
                self.lastSummary = summary
                DiagnosticsLog.write(summary)
            }
            #if DEBUG
            // Something is on screen but nothing could be parsed: save the tree once in a while.
            // Debug builds only: the tree holds notification text and widget contents,
            // which must not be written to disk without the user asking (menu item).
            if found.isEmpty, summary.contains("parsed=0"), now.timeIntervalSince(self.lastAutoDump) > 30 {
                self.lastAutoDump = now
                Self.writeDump(pid: pid, reveal: false)
            }
            #endif
            self.seen.prune(at: now)
            var fresh: [NotificationItem] = []
            for item in found {
                let content = "\(item.bundleID ?? item.appName ?? "")|\(item.title)|\(item.body)"
                if self.seen.isNew(id: item.bannerID, content: content, at: now) { fresh.append(item) }
            }
            // Banners already on screen when Eave starts are not replayed.
            guard self.primed else {
                self.primed = true
                return
            }
            // Many at once means the Notification Center panel was opened: those are
            // old notifications, now marked as seen, not new ones.
            guard !fresh.isEmpty, found.count <= 3 else { return }
            DispatchQueue.main.async { fresh.forEach(self.post) }
        }
    }

    private var cachedNotificationCenterPID: pid_t?

    /// Notification Center's pid, looked up once and again only if it restarts
    /// (listing running apps every second is not free).
    private func notificationCenterPID() -> pid_t? {
        if let pid = cachedNotificationCenterPID, kill(pid, 0) == 0 { return pid }
        cachedNotificationCenterPID = NSRunningApplication
            .runningApplications(withBundleIdentifier: Self.notificationCenterID).first?.processIdentifier
        return cachedNotificationCenterPID
    }

    func post(_ item: NotificationItem) {
        guard !isMuted(item) else { return }
        #if DEBUG
        DiagnosticsLog.write("posted app=\(item.appName ?? "-") bundle=\(item.bundleID ?? "-") title=\(item.title.debugDescription) body=\(item.body.debugDescription)")
        #else
        DiagnosticsLog.write("posted bundle=\(item.bundleID ?? "-")")
        #endif
        history.insert(item, at: 0)
        if history.count > 30 { history.removeLast(history.count - 30) }
        show(item)
    }

    private func show(_ item: NotificationItem) {
        activeWork?.cancel()
        active = item
        let work = DispatchWorkItem { [weak self] in self?.active = nil }
        activeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.displayDuration, execute: work)
    }

    /// Replaces state with fixed data (used by `--snapshot`).
    func setPreview(history: [NotificationItem], active: NotificationItem?) {
        isPreview = true
        isTrusted = true
        self.history = history
        self.active = active
    }

    // MARK: - Reading the Accessibility tree

    /// Desktop-widget windows seen before, so their trees aren't walked on every
    /// poll. Accessed only on `queue`.
    private static var knownWidgetWindows: [AXUIElement] = []

    /// Returns the parsed banners plus a one-line summary for the diagnostics log.
    private static func readBanners(pid: pid_t) -> ([NotificationItem], String) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)

        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw)
        let listed = (raw as? [AXUIElement]) ?? []
        // On macOS 26 the banner overlay is not always in the window list, so also
        // look at the app's direct children.
        let children = app.children(of: kAXChildrenAttribute)
        var windows = listed
        for child in children where child.string(kAXRoleAttribute) != (kAXMenuBarRole as String)
            && !windows.contains(where: { CFEqual($0, child) }) {
            windows.append(child)
        }
        var summary = "windows=\(listed.count) children=\(children.count) axError=\(error.rawValue)"

        knownWidgetWindows.removeAll { known in !windows.contains { CFEqual($0, known) } }

        var items: [NotificationItem] = []
        for window in windows {
            if knownWidgetWindows.contains(where: { CFEqual($0, window) }) {
                summary += " | widget"
                continue
            }
            let size = window.size ?? .zero
            let role = window.string(kAXRoleAttribute) ?? "?"
            summary += " | \(role) \(Int(size.width))x\(Int(size.height))"
            // Note: banners are drawn in a full-screen overlay on macOS 26, so the
            // window size can't be used to tell banners from the panel.

            let descendants = window.descendants(maxDepth: 12)
            // Desktop widgets (Calendar, Reminders…) also live in Notification Center.
            if descendants.contains(where: { $0.string(kAXIdentifierAttribute)?.hasPrefix("widget-") == true }) {
                knownWidgetWindows.append(window)
                summary += " skipped(widget)"
                continue
            }
            let banners = descendants.filter(isBanner)
            let candidates = banners.isEmpty ? [window] : banners
            var parsed = 0
            for banner in candidates {
                if let item = parse(banner) {
                    items.append(item)
                    parsed += 1
                }
            }
            summary += " banners=\(banners.count) parsed=\(parsed)"
        }
        return (items, summary)
    }

    private static func isBanner(_ element: AXUIElement) -> Bool {
        let subrole = element.string(kAXSubroleAttribute) ?? ""
        return subrole.contains("NotificationCenterBanner") || subrole.contains("NotificationCenterAlert")
    }

    private static func parse(_ banner: AXUIElement) -> NotificationItem? {
        // The spoken description starts with the sender's (localized) app name:
        // "Mesajlar, Deniz, Are we still on…".
        let description = banner.string(kAXDescriptionAttribute)
        let descriptionApp = description?.components(separatedBy: ", ").first.map(AppDirectory.normalize)

        // Some macOS versions also tag banners with the sender's bundle id.
        var bundleID = banner.string("AXStackingIdentifier").flatMap { $0.contains(".") ? $0 : nil }
        var appURL = bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        if appURL == nil, let descriptionApp, let found = AppDirectory.shared.app(named: descriptionApp) {
            appURL = found.url
            bundleID = found.bundleID
        }
        let appName = appURL.map(AppDirectory.displayName(of:)) ?? descriptionApp

        // macOS 26 labels the texts "title", "subtitle" and "body".
        let textElements = banner.descendants(maxDepth: 8)
            .filter { $0.string(kAXRoleAttribute) == (kAXStaticTextRole as String) }
        func text(_ identifier: String) -> String? {
            textElements.first { $0.string(kAXIdentifierAttribute) == identifier }?
                .string(kAXValueAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var title: String?
        var bodyLines: [String] = []
        if let labeledTitle = text("title"), !labeledTitle.isEmpty {
            title = labeledTitle
            bodyLines = [text("subtitle"), text("body")].compactMap { $0 }.filter { !$0.isEmpty }
        } else {
            // Older layouts: take the texts in order, skipping the app name and timestamps.
            var lines = textElements
                .compactMap { $0.string(kAXValueAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != appName && !isTimestamp($0) }
            if lines.isEmpty, let description {
                lines = description.components(separatedBy: ", ").filter { $0 != descriptionApp }
            }
            title = lines.first
            bodyLines = Array(lines.dropFirst())
        }
        guard let title else { return nil }

        return NotificationItem(appName: appName, bundleID: bundleID,
                                bannerID: banner.string(kAXIdentifierAttribute),
                                icon: appURL.map { NSWorkspace.shared.icon(forFile: $0.path) },
                                title: title, body: bodyLines.joined(separator: "\n"),
                                date: Date(), element: banner)
    }

    /// "now", "şimdi", "2m ago", "5 dk önce"…
    private static func isTimestamp(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard lower.count <= 14 else { return false }
        return ["now", "şimdi", "ago", "önce"].contains { lower.contains($0) }
    }

    // MARK: - Debugging

    /// Writes Notification Center's Accessibility tree to a log file, so the parser
    /// can be adjusted when a macOS update changes the banner layout.
    func saveDebugDump() {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.notificationCenterID)
            .first?.processIdentifier else { return }
        queue.async { Self.writeDump(pid: pid, reveal: true) }
    }

    /// Writes the tree to `~/Library/Logs/Eave/notification-tree.txt`. Call on `queue`.
    private static func writeDump(pid: pid_t, reveal: Bool) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var out = "Eave notification dump \(Date())\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\ntrusted: \(AXIsProcessTrusted())\n\n"
        let listed = app.children(of: kAXWindowsAttribute)
        out += "-- windows (\(listed.count))\n"
        for window in listed { dump(window, depth: 0, into: &out) }
        let others = app.children(of: kAXChildrenAttribute).filter { child in !listed.contains { CFEqual($0, child) } }
        out += "-- other children (\(others.count))\n"
        for child in others { dump(child, depth: 0, into: &out) }
        let file = DiagnosticsLog.directory.appendingPathComponent("notification-tree.txt")
        try? out.write(to: file, atomically: true, encoding: .utf8)
        DiagnosticsLog.write("saved tree dump (\(out.count) chars)")
        if reveal {
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }

    private static func dump(_ element: AXUIElement, depth: Int, into out: inout String) {
        guard depth < 14 else { return }
        let attrs = [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, "AXStackingIdentifier",
                     kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
        let parts = attrs.compactMap { name -> String? in
            guard let value = element.string(name), !value.isEmpty else { return nil }
            return "\(name.replacingOccurrences(of: "AX", with: ""))=\(value.debugDescription)"
        }
        var line = String(repeating: "  ", count: depth) + parts.joined(separator: " ")
        if let size = element.size { line += " size=\(Int(size.width))x\(Int(size.height))" }
        out += line + "\n"
        for child in element.children(of: kAXChildrenAttribute) {
            dump(child, depth: depth + 1, into: &out)
        }
    }
}

// MARK: - AXUIElement helpers

private extension AXUIElement {
    func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    func string(_ attribute: String) -> String? {
        value(attribute) as? String
    }

    func children(of attribute: String) -> [AXUIElement] {
        (value(attribute) as? [AXUIElement]) ?? []
    }

    var size: CGSize? {
        guard let raw = value(kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        // The type check above guarantees this is an AXValue.
        return AXValueGetValue(raw as! AXValue, .cgSize, &size) ? size : nil
    }

    /// Depth-first list of all descendants, capped so a huge tree can't stall us.
    func descendants(maxDepth: Int, limit: Int = 400) -> [AXUIElement] {
        var result: [AXUIElement] = []
        func walk(_ element: AXUIElement, depth: Int) {
            guard depth < maxDepth, result.count < limit else { return }
            for child in element.children(of: kAXChildrenAttribute) {
                result.append(child)
                walk(child, depth: depth + 1)
            }
        }
        walk(self, depth: 0)
        return result
    }
}

/// Appends timestamped lines to `~/Library/Logs/Eave/eave.log`.
enum DiagnosticsLog {
    static let directory: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Eave")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let lock = NSLock()

    static func write(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        let file = directory.appendingPathComponent("eave.log")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: file)
        }
    }
}

/// Finds installed apps by the localized name Notification Center shows.
final class AppDirectory {
    static let shared = AppDirectory()

    private let lock = NSLock()
    private var byName: [String: URL] = [:]
    private var lastScan = Date.distantPast

    /// The app's name in the user's language (what Notification Center shows).
    /// Matched against the system's languages, not Eave's: a language picked for
    /// Eave alone must not change how banners are read.
    static func displayName(of url: URL) -> String {
        if let bundle = Bundle(url: url),
           let language = Bundle.preferredLocalizations(from: bundle.localizations,
                                                       forPreferences: systemLanguages).first {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let value = localizedInfoValue(key, in: bundle, language: language) { return normalize(value) }
            }
        }
        let name = FileManager.default.displayName(atPath: url.path)
        return normalize(name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
    }

    private static var systemLanguages: [String] {
        CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                               kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? Locale.preferredLanguages
    }

    private static func localizedInfoValue(_ key: String, in bundle: Bundle, language: String) -> String? {
        if #available(macOS 15.4, *) {
            // Also reads the newer .loctable format.
            let value = bundle.localizedString(forKey: key, value: nil, table: "InfoPlist",
                                               localizations: [Locale.Language(identifier: language)])
            return value != key && !value.isEmpty ? value : nil
        }
        guard let path = bundle.path(forResource: "InfoPlist", ofType: "strings",
                                     inDirectory: nil, forLocalization: language),
              let strings = NSDictionary(contentsOfFile: path) as? [String: String],
              let value = strings[key], !value.isEmpty
        else { return nil }
        return value
    }

    /// Drops invisible direction marks (WhatsApp's name starts with U+200E) and spaces.
    static func normalize(_ name: String) -> String {
        let marks = CharacterSet(charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}")
        return String(name.unicodeScalars.filter { !marks.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func app(named rawName: String) -> (url: URL, bundleID: String?)? {
        let name = Self.normalize(rawName)
        if let running = NSWorkspace.shared.runningApplications.first(where: { Self.normalize($0.localizedName ?? "") == name }),
           let url = running.bundleURL {
            return (url, running.bundleIdentifier)
        }
        lock.lock(); defer { lock.unlock() }
        // Rescan at most once a minute so newly installed apps are picked up.
        if byName[name] == nil, Date().timeIntervalSince(lastScan) > 60 { scan() }
        guard let url = byName[name] else { return nil }
        return (url, Bundle(url: url)?.bundleIdentifier)
    }

    private func scan() {
        lastScan = Date()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/Applications/Utilities", "/System/Applications",
                     "/System/Applications/Utilities", "\(home)/Applications"]
        for root in roots {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.hasSuffix(".app") {
                let url = URL(fileURLWithPath: root).appendingPathComponent(name)
                byName[Self.displayName(of: url)] = url
                byName[Self.normalize(String(name.dropLast(4)))] = url // English name too
            }
        }
    }
}
