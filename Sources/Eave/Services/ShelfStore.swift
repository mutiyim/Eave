import Foundation

/// One file parked on the shelf.
struct ShelfItem: Codable, Identifiable, Equatable {
    let id: UUID
    /// Follows the file when it is moved or renamed.
    var bookmark: Data
    /// Where the file was last seen; names a missing item.
    var path: String
    /// A copy Eave received from a file promise. Only these are ever moved to the Trash.
    let isReceived: Bool
    /// Put here by Eave as a new screenshot. Missing in lists from before 0.5.0.
    var isScreenshot: Bool?

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}

/// The files on the shelf. A file that already exists is only referenced: it is
/// never copied, moved or deleted. Pass `nil` for an in-memory store that reads
/// and writes nothing (used by `--snapshot`).
@MainActor
final class ShelfStore: ObservableObject {
    static let capacity = 50
    /// Older screenshots leave the shelf by themselves; the files stay where they are.
    static let screenshotLimit = 10
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Eave/Shelf", isDirectory: true)
    }

    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var missing: Set<UUID> = []

    private let directory: URL?
    private let files = FileManager.default
    private let trash: (URL) throws -> Void

    /// Where promised files are received, one folder per promise.
    var receivedFolder: URL? { directory?.appendingPathComponent("Received", isDirectory: true) }
    private var listFile: URL? { directory?.appendingPathComponent("shelf.json") }

    var isFull: Bool { items.count >= Self.capacity }

    init(directory: URL?,
         trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.directory = directory
        self.trash = trash
        guard let listFile, let data = try? Data(contentsOf: listFile) else { return }
        if let stored = try? JSONDecoder().decode([ShelfItem].self, from: data) {
            items = stored
            refresh()
        } else {
            // Keep an unreadable list instead of overwriting it with an empty one.
            try? files.moveItem(at: listFile, to: listFile.appendingPathExtension("unreadable-\(UUID().uuidString)"))
        }
    }

    /// Parks files, skipping ones already there. Returns those that did not fit.
    @discardableResult
    func add(_ urls: [URL], isReceived: Bool = false, isScreenshot: Bool = false) -> [URL] {
        refresh()
        var rejected: [URL] = []
        for url in urls where url.isFileURL {
            let path = Self.canonicalPath(url)
            if items.contains(where: { Self.canonicalPath($0.url) == path }) { continue }
            guard !isFull else {
                rejected.append(url)
                continue
            }
            guard let bookmark = try? url.bookmarkData() else { continue }
            items.append(ShelfItem(id: UUID(), bookmark: bookmark, path: url.path,
                                   isReceived: isReceived && isInReceivedFolder(url),
                                   isScreenshot: isScreenshot ? true : nil))
        }
        save()
        return rejected
    }

    /// Adds screenshots, dropping the oldest ones first. Returns those that did not fit.
    func addScreenshots(_ urls: [URL]) -> [URL] {
        let urls = Array(urls.suffix(Self.screenshotLimit))
        let old = items.filter { $0.isScreenshot == true }
        remove(Set(old.prefix(max(0, old.count + urls.count - Self.screenshotLimit)).map(\.id)))
        return add(urls, isScreenshot: true)
    }

    func remove(_ id: UUID) {
        remove([id])
    }

    func clear() {
        remove(Set(items.map(\.id)))
    }

    private func remove(_ ids: Set<UUID>) {
        // Current paths first: a received copy the user moved out is theirs now.
        refresh()
        for item in items where ids.contains(item.id) && item.isReceived {
            discardReceived(item.url)
        }
        items.removeAll { ids.contains($0.id) }
        missing.subtract(ids)
        save()
    }

    /// Follows moved files and notes which ones are gone.
    func refresh() {
        guard directory != nil else { return }
        var updated = items
        var gone: Set<UUID> = []
        for index in updated.indices {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: updated[index].bookmark,
                                     options: [.withoutUI, .withoutMounting],
                                     bookmarkDataIsStale: &isStale),
                  files.fileExists(atPath: url.path),
                  !Self.isInTrash(url) // bookmarks follow files there
            else {
                gone.insert(updated[index].id)
                continue
            }
            updated[index].path = url.path
            if isStale, let fresh = try? url.bookmarkData() { updated[index].bookmark = fresh }
        }
        if missing != gone { missing = gone }
        if updated != items {
            items = updated
            save()
        }
    }

    // MARK: - Received copies

    /// A new, empty folder for one file promise.
    func makeReceiveFolder() -> URL? {
        guard let folder = receivedFolder?.appendingPathComponent(UUID().uuidString, isDirectory: true),
              (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
        else { return nil }
        return folder
    }

    /// Moves a copy Eave received to the Trash, since it may have been edited.
    /// Anything that is not really inside the received folder, symlinks
    /// included, is left alone, and so is a file that can't be trashed.
    func discardReceived(_ url: URL) {
        if isInReceivedFolder(url) { try? trash(url) }
        removeIfEmpty(url.deletingLastPathComponent())
    }

    /// Takes a received copy that has no room on the shelf out to the temporary
    /// folder, which macOS empties, so it can still be sent.
    func moveToTemporary(_ url: URL) -> URL? {
        guard isInReceivedFolder(url) else { return nil }
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        guard (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              (try? files.moveItem(at: url, to: target)) != nil else { return nil }
        removeIfEmpty(url.deletingLastPathComponent())
        return target
    }

    static func isInTrash(_ url: URL) -> Bool {
        url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// `rmdir` only ever removes an empty folder.
    func removeIfEmpty(_ folder: URL) {
        if isInReceivedFolder(folder) { rmdir(folder.path) }
    }

    /// Strictly inside, after resolving every symlink on the way; a symlink itself does not count.
    private func isInReceivedFolder(_ url: URL) -> Bool {
        guard let root = receivedFolder, !Self.isSymlink(root), !Self.isSymlink(url) else { return false }
        let inner = url.resolvingSymlinksInPath().pathComponents
        let outer = root.resolvingSymlinksInPath().pathComponents
        return inner.count > outer.count && inner.starts(with: outer)
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private static func canonicalPath(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    private func save() {
        guard let directory, let listFile, let data = try? JSONEncoder().encode(items) else { return }
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: listFile, options: .atomic)
    }

    /// Sample rows for `--snapshot`.
    func setPreview(_ paths: [String]) {
        items = paths.map { ShelfItem(id: UUID(), bookmark: Data(), path: $0, isReceived: false) }
    }
}
