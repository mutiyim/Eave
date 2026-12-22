import AppKit

/// Where a dragged file lands in the Shelf tab.
enum DropTarget {
    case shelf, airDrop
}

extension NSPasteboard {
    /// Files on disk, or files an app promises to write (Photos, Mail).
    var carriesFiles: Bool {
        let wanted = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
            + [.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")]
        return types?.contains(where: wanted.contains) == true
    }

    var fileURLs: [URL] {
        readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}

extension NotchViewModel {
    /// Parks or sends what was dropped. False when there is nothing to take.
    func drop(_ pasteboard: NSPasteboard, on target: DropTarget) -> Bool {
        // A promise wins over a URL: the URL next to it may not outlive the drag.
        let objects = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self, NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) ?? []
        let urls = objects.compactMap { $0 as? URL }
        let promises = objects.compactMap { $0 as? NSFilePromiseReceiver }
        guard !urls.isEmpty || !promises.isEmpty else { return false }
        if target == .shelf { shelf.add(urls) }

        var toSend = urls
        var pending = 0
        let sendWhenComplete = { [weak self] in
            // Not from inside the drag callback.
            guard target == .airDrop, pending == 0 else { return }
            DispatchQueue.main.async { self?.airDrop.send(toSend) }
        }
        for promise in promises {
            guard target == .airDrop || !shelf.isFull, let folder = shelf.makeReceiveFolder() else { continue }
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.promiseQueue) { [weak self] url, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    pending -= 1
                    if error != nil {
                        self.shelf.removeIfEmpty(folder)
                    } else if self.shelf.add([url], isReceived: true).isEmpty {
                        // Sent copies stay on the shelf too, so they can be removed.
                        toSend.append(url)
                    } else if target == .airDrop {
                        // No room on the shelf, but it was meant to be sent.
                        if let copy = self.shelf.moveToTemporary(url) { toSend.append(copy) }
                    } else {
                        self.shelf.discardReceived(url)
                    }
                    sendWhenComplete()
                }
            }
            // The names are known once receiving has started.
            pending += max(promise.fileNames.count, 1)
        }
        sendWhenComplete()
        return true
    }

    private static let promiseQueue = OperationQueue()
}
