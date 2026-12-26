import Foundation

/// Picks the files that are new and finished out of repeated looks at one folder.
/// Files are told apart by inode, so renaming an old one doesn't make it new.
struct NewFiles {
    enum Verdict { case match, other, unfinished }
    /// Browsers mark a file a moment after it gets its final name.
    static let patience: TimeInterval = 15

    private var known: Set<UInt64>?
    private var waiting: [UInt64: Date] = [:]

    /// True while another look may turn up something without the folder changing.
    private(set) var needsAnotherLook = false

    /// The first look only records what is there. It still asks for verdicts, so that
    /// `verdict` can remember the marks of old files.
    mutating func look(at files: [(inode: UInt64, url: URL)], now: Date, verdict: (URL) -> Verdict) -> [URL] {
        let present = Set(files.map(\.inode))
        guard var known else {
            known = present
            for file in files { _ = verdict(file.url) }
            return []
        }
        known.formIntersection(present)
        waiting = waiting.filter { present.contains($0.key) }
        needsAnotherLook = false
        var found: [URL] = []
        for file in files where !known.contains(file.inode) {
            switch verdict(file.url) {
            case .match:
                found.append(file.url)
                known.insert(file.inode)
                waiting[file.inode] = nil
            case .unfinished:
                waiting[file.inode] = nil // its patience starts once it has a final name
            case .other:
                let since = waiting[file.inode] ?? now
                waiting[file.inode] = since
                if now.timeIntervalSince(since) >= Self.patience {
                    known.insert(file.inode)
                    waiting[file.inode] = nil
                } else {
                    needsAnotherLook = true
                }
            }
        }
        self.known = known
        return found
    }
}

/// Watches one folder, without its subfolders, and reports new files. Reading the
/// folder makes macOS ask the user for access the first time.
final class FolderWatcher {
    private let folder: URL
    private let verdict: (URL) -> NewFiles.Verdict
    private let onNew: ([URL]) -> Void
    private let onBlocked: (Bool) -> Void
    private let queue = DispatchQueue(label: "com.eave.folder", qos: .utility)
    // On `queue`.
    private var files = NewFiles()
    private var source: DispatchSourceFileSystemObject?
    private var lookWork: DispatchWorkItem?
    private var isStopped = false

    /// `verdict` runs on a background queue, the two callbacks on the main one.
    init(folder: URL, verdict: @escaping (URL) -> NewFiles.Verdict,
         onNew: @escaping ([URL]) -> Void, onBlocked: @escaping (Bool) -> Void) {
        self.folder = folder
        self.verdict = verdict
        self.onNew = onNew
        self.onBlocked = onBlocked
        queue.async { self.begin() }
    }

    func stop() {
        queue.async { [self] in
            isStopped = true
            lookWork?.cancel()
            source?.cancel()
            source = nil
        }
    }

    private func begin() {
        guard !isStopped else { return }
        source?.cancel()
        source = nil
        // Listing first: it waits for the user's answer to the system's question.
        let isReadable = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
        let descriptor = isReadable ? open(folder.path, O_EVTONLY) : -1
        DispatchQueue.main.async { [onBlocked] in onBlocked(descriptor < 0) }
        guard descriptor >= 0 else {
            // The switch in System Settings doesn't tell Eave, and the folder may come back.
            queue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.begin() }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .delete, .rename], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let source = self.source else { return }
            if source.data.contains(.write) {
                self.look(after: 0.3)
            } else {
                self.files = NewFiles()
                self.begin()
            }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
        look(after: 0)
    }

    private func look(after delay: TimeInterval) {
        lookWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.look() }
        lookWork = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func look() {
        guard !isStopped, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let entries: [(UInt64, URL)] = names.compactMap { name in
            let url = folder.appendingPathComponent(name)
            var info = stat()
            return lstat(url.path, &info) == 0 ? (UInt64(info.st_ino), url) : nil
        }
        let found = files.look(at: entries, now: Date(), verdict: verdict)
        if !found.isEmpty { DispatchQueue.main.async { [onNew] in onNew(found) } }
        if files.needsAnotherLook { look(after: 2) }
    }
}
