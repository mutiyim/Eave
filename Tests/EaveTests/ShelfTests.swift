import XCTest
@testable import Eave

/// Everything here happens in a temporary folder.
@MainActor
final class ShelfStoreTests: XCTestCase {
    private var root: URL!
    private var files: URL!
    private var shelfDirectory: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("EaveShelfTests-\(UUID().uuidString)")
        files = root.appendingPathComponent("user")
        shelfDirectory = root.appendingPathComponent("support")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? files).appendingPathComponent(name)
        try name.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testTrashedFilesCountAsMissing() {
        XCTAssertTrue(ShelfStore.isInTrash(URL(fileURLWithPath: "/Users/a/.Trash/b.txt")))
        XCTAssertTrue(ShelfStore.isInTrash(URL(fileURLWithPath: "/Volumes/X/.Trashes/501/b.txt")))
        XCTAssertFalse(ShelfStore.isInTrash(URL(fileURLWithPath: "/Users/a/Trash/b.txt")))
    }

    func testOnlyReceivedCopiesMoveToTemporary() throws {
        let store = makeStore()
        let copy = try XCTUnwrap(store.makeReceiveFolder()).appendingPathComponent("photo.jpg")
        try Data("x".utf8).write(to: copy)
        let moved = try XCTUnwrap(store.moveToTemporary(copy))
        defer { try? FileManager.default.removeItem(at: moved.deletingLastPathComponent()) }
        XCTAssertEqual(try Data(contentsOf: moved), Data("x".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))

        let original = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        try Data("y".utf8).write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }
        XCTAssertNil(store.moveToTemporary(original))
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }

    /// Stands in for the Trash, which tests never touch.
    private var trash: URL { root.appendingPathComponent("trash") }

    private func makeStore(failsToTrash: Bool = false) -> ShelfStore {
        let trash = trash
        return ShelfStore(directory: shelfDirectory) { url in
            if failsToTrash { throw CocoaError(.featureUnsupported) }
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func receive(_ name: String, into store: ShelfStore) throws -> URL {
        let url = try makeFile(name, in: try XCTUnwrap(store.makeReceiveFolder()))
        XCTAssertTrue(store.add([url], isReceived: true).isEmpty)
        return url
    }

    func testSurvivesARestart() throws {
        let file = try makeFile("a.txt")
        makeStore().add([file])
        let reloaded = makeStore()
        XCTAssertEqual(reloaded.items.map(\.name), ["a.txt"])
        XCTAssertEqual(reloaded.items.first?.isReceived, false)
        XCTAssertTrue(reloaded.missing.isEmpty)
    }

    func testNoDuplicates() throws {
        let file = try makeFile("a.txt")
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: files)
        let store = makeStore()
        store.add([file, file])
        store.add([link.appendingPathComponent("a.txt")])
        XCTAssertEqual(store.items.count, 1)
    }

    func testCap() throws {
        let store = makeStore()
        let many = try (0..<52).map { try makeFile("\($0).txt") }
        XCTAssertEqual(store.add(many), Array(many.suffix(2)))
        XCTAssertEqual(store.items.count, ShelfStore.capacity)
        XCTAssertTrue(store.isFull)
        // One that is already there is not "rejected".
        XCTAssertTrue(store.add([many[0]]).isEmpty)
        XCTAssertTrue(many.allSatisfy(exists))
    }

    func testFollowsAMovedFileAndDimsAMissingOne() throws {
        let file = try makeFile("a.txt")
        let store = makeStore()
        store.add([file])
        let moved = files.appendingPathComponent("b.txt")
        try FileManager.default.moveItem(at: file, to: moved)
        store.refresh()
        XCTAssertEqual(store.items.first?.name, "b.txt")
        XCTAssertTrue(store.missing.isEmpty)

        try FileManager.default.removeItem(at: moved)
        store.refresh()
        let id = try XCTUnwrap(store.items.first?.id)
        XCTAssertEqual(store.missing, [id])
        store.remove(id)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testRemovingNeverTouchesAnOriginal() throws {
        let file = try makeFile("a.txt")
        let other = try makeFile("b.txt")
        let store = makeStore()
        // Claiming an original is a received copy changes nothing.
        store.add([file], isReceived: true)
        store.add([other])
        store.remove(try XCTUnwrap(store.items.first?.id))
        store.clear()
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(try String(contentsOf: file), "a.txt")
        XCTAssertTrue(exists(other))
    }

    func testRemovingAReceivedCopyMovesItToTheTrash() throws {
        let store = makeStore()
        let copy = try receive("photo.jpg", into: store)
        XCTAssertEqual(store.items.first?.isReceived, true)
        store.remove(try XCTUnwrap(store.items.first?.id))
        XCTAssertFalse(exists(copy))
        XCTAssertFalse(exists(copy.deletingLastPathComponent()))
        XCTAssertTrue(exists(try XCTUnwrap(store.receivedFolder)))
        XCTAssertEqual(try String(contentsOf: trash.appendingPathComponent("photo.jpg")), "photo.jpg")
    }

    func testACopyThatCannotBeTrashedStays() throws {
        let store = makeStore(failsToTrash: true)
        let copy = try receive("photo.jpg", into: store)
        store.clear()
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(try String(contentsOf: copy), "photo.jpg")
    }

    func testAReceivedCopyMovedOutBelongsToTheUser() throws {
        let store = makeStore()
        let copy = try receive("photo.jpg", into: store)
        let moved = files.appendingPathComponent("photo.jpg")
        try FileManager.default.moveItem(at: copy, to: moved)
        store.clear()
        XCTAssertTrue(exists(moved))
    }

    func testDeletionIsRefusedOutsideTheFolder() throws {
        let store = makeStore()
        let folder = try XCTUnwrap(store.makeReceiveFolder())
        let received = try XCTUnwrap(store.receivedFolder)
        let original = try makeFile("original.txt")

        let fileLink = folder.appendingPathComponent("file-link")
        try FileManager.default.createSymbolicLink(at: fileLink, withDestinationURL: original)
        let folderLink = received.appendingPathComponent("folder-link")
        try FileManager.default.createSymbolicLink(at: folderLink, withDestinationURL: files)

        for url in [original, fileLink, folderLink, folderLink.appendingPathComponent("original.txt"),
                    received.appendingPathComponent("../../user/original.txt"), received, shelfDirectory!] {
            store.discardReceived(url)
            XCTAssertTrue(exists(original), url.path)
            XCTAssertTrue(exists(files), url.path)
            XCTAssertTrue(exists(received), url.path)
        }
        XCTAssertNoThrow(try FileManager.default.destinationOfSymbolicLink(atPath: folderLink.path))
        XCTAssertFalse(exists(trash))
    }

    func testAReceivedFolderThatIsASymlinkDeletesNothing() throws {
        let original = try makeFile("original.txt")
        try FileManager.default.createDirectory(at: shelfDirectory, withIntermediateDirectories: true)
        let store = makeStore()
        let received = try XCTUnwrap(store.receivedFolder)
        try FileManager.default.createSymbolicLink(at: received, withDestinationURL: files)
        store.discardReceived(received.appendingPathComponent("original.txt"))
        XCTAssertTrue(exists(original))
    }

    func testAnUnreadableListIsKept() throws {
        try FileManager.default.createDirectory(at: shelfDirectory, withIntermediateDirectories: true)
        _ = try makeFile("shelf.json", in: shelfDirectory)
        makeStore().add([try makeFile("a.txt")])
        let names = try FileManager.default.contentsOfDirectory(atPath: shelfDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("shelf.json.unreadable-") })
    }
}

final class FileDragTests: XCTestCase {
    func testNeedsANewDragThatCarriesFiles() {
        var drag = FileDrag(changeCount: 4)
        // Moving a window or selecting text leaves the old contents behind.
        XCTAssertFalse(drag.isUnderWay(changeCount: 4) { true })
        XCTAssertFalse(drag.isUnderWay(changeCount: 5) { false })
        XCTAssertTrue(drag.isUnderWay(changeCount: 5) { true })
        drag.reset(changeCount: 5)
        XCTAssertFalse(drag.isUnderWay(changeCount: 5) { true })
    }

    /// A private pasteboard, never the real drag pasteboard.
    func testWhichContentsCountAsFiles() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects(["some text" as NSString])
        XCTAssertFalse(pasteboard.carriesFiles)
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(string: "https://example.com")! as NSURL])
        XCTAssertFalse(pasteboard.carriesFiles)
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/tmp/a.txt") as NSURL])
        XCTAssertTrue(pasteboard.carriesFiles)
        pasteboard.clearContents()
        pasteboard.declareTypes([NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-content-type")], owner: nil)
        XCTAssertTrue(pasteboard.carriesFiles)
    }
}
