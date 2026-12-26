import Foundation

/// New screenshots and finished downloads. Off until the user turns them on,
/// because macOS asks for access to the folders.
@MainActor
final class FileAlerts: ObservableObject {
    /// macOS doesn't let Eave read the folder.
    @Published private(set) var screenshotsBlocked = false
    @Published private(set) var downloadsBlocked = false

    var onScreenshots: (([URL]) -> Void)?
    var onDownloads: (([URL]) -> Void)?

    private var screenshots: FolderWatcher?
    private var downloads: FolderWatcher?
    private var screenshotFolder: URL?

    func setScreenshots(_ enabled: Bool) {
        let folder = enabled ? Self.screenshotFolder() : nil
        guard folder != screenshotFolder else { return }
        screenshotFolder = folder
        screenshots?.stop()
        screenshots = folder.map { folder in
            FolderWatcher(folder: folder, verdict: ScreenshotMarks().verdict,
                          onNew: { [weak self] urls in MainActor.assumeIsolated { self?.onScreenshots?(urls) } },
                          onBlocked: { [weak self] blocked in MainActor.assumeIsolated {
                              guard let self, self.screenshotFolder == folder else { return }
                              self.screenshotsBlocked = blocked
                          } })
        }
        if folder == nil { screenshotsBlocked = false }
    }

    func setDownloads(_ enabled: Bool) {
        guard enabled != (downloads != nil) else { return }
        downloads?.stop()
        downloads = nil
        guard enabled, let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            downloadsBlocked = false
            return
        }
        let marks = DownloadMarks()
        downloads = FolderWatcher(folder: folder, verdict: marks.verdict,
                                  onNew: { [weak self] urls in MainActor.assumeIsolated { self?.onDownloads?(urls) } },
                                  onBlocked: { [weak self] blocked in MainActor.assumeIsolated {
                                      guard let self, self.downloads != nil else { return }
                                      self.downloadsBlocked = blocked
                                  } })
    }

    /// Where macOS saves screenshots: the desktop, unless changed in the Screenshot app.
    static func screenshotFolder(_ location: String? = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")) -> URL {
        guard let location, !location.isEmpty else {
            return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        }
        return URL(fileURLWithPath: (location as NSString).expandingTildeInPath, isDirectory: true)
    }
}

/// The marks macOS and browsers leave on files, which work in every language.
enum FileMarks {
    private static let unfinishedExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload", "tmp"]

    /// Hidden, or named the way browsers name a file they are still writing.
    static func isUnfinished(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix(".") || unfinishedExtensions.contains(url.pathExtension.lowercased())
            || FileManager.default.fileExists(atPath: url.path + ".part") // Firefox
    }

    static func attribute(_ name: String, of url: URL) -> Data? {
        let size = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        return read == size ? data : nil
    }

    /// The same for a file and its copies, which keep the date and the size.
    static func fingerprint(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey]),
              let created = values.creationDate else { return nil }
        // Whole seconds, in case the copy went through a disk that keeps no more.
        return "\(Int(created.timeIntervalSince1970))-\(values.fileSize ?? -1)"
    }
}

/// Tells new screenshots from other files. A copy, such as one dragged from the
/// shelf back to the desktop, carries the same marks but doesn't count again.
final class ScreenshotMarks {
    private var seen: Set<String> = []

    func verdict(_ url: URL) -> NewFiles.Verdict {
        if FileMarks.isUnfinished(url) { return .unfinished }
        guard FileMarks.attribute("com.apple.metadata:kMDItemIsScreenCapture", of: url) != nil,
              let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
              Date().timeIntervalSince(created) < 120, // not an old one moved back here
              let fingerprint = FileMarks.fingerprint(url) else { return .other }
        return seen.insert(fingerprint).inserted ? .match : .other
    }
}

/// Tells downloads from other files by macOS's quarantine mark. Files unpacked from
/// a downloaded archive inherit its mark, id included, so each id counts once.
final class DownloadMarks {
    private var seen: Set<String> = []

    func verdict(_ url: URL) -> NewFiles.Verdict {
        if FileMarks.isUnfinished(url) { return .unfinished }
        guard let data = FileMarks.attribute("com.apple.quarantine", of: url),
              let mark = String(data: data, encoding: .utf8) else { return .other }
        let id = mark.split(separator: ";", omittingEmptySubsequences: false).dropFirst(3).first.map(String.init) ?? ""
        guard let key = id.isEmpty ? FileMarks.fingerprint(url) : id else { return .match }
        return seen.insert(key).inserted ? .match : .other
    }
}
