import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Files parked in the island, with drop targets while a file is dragged.
struct ShelfTabView: View {
    static let airDropWidth: CGFloat = 120
    static let zoneSpacing: CGFloat = 8

    @ObservedObject var model: NotchViewModel
    @ObservedObject var shelf: ShelfStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            files
                .opacity(model.isFileDrag ? 0 : 1)
            if model.isFileDrag { dropZones.transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.notchDrop, value: model.isFileDrag)
        // On top of the tiles, and always there so that no drop arrives before it.
        .overlay { if !Snapshot.isRendering { DropCatcher(model: model) } }
        .onAppear(perform: shelf.refresh)
    }

    @ViewBuilder
    private var files: some View {
        if shelf.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.4))
                Text("Drag files to the notch to keep them here")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        } else {
            VStack(spacing: 6) {
                headerRow
                ViewThatFits(in: .horizontal) {
                    tiles.frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView(.horizontal, showsIndicators: false) { tiles }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var headerRow: some View {
        let present = shelf.items.filter { !shelf.missing.contains($0.id) }.map(\.url)
        return HStack(spacing: 12) {
            Text(shelf.isFull ? String(localized: "Shelf is full (\(ShelfStore.capacity) files)")
                              : Self.fileCount(shelf.items.count))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(shelf.isFull ? .orange : .white.opacity(0.4))
            Spacer()
            Group {
                if !present.isEmpty && AirDrop.canSend(present) || Snapshot.isRendering {
                    Button("AirDrop all") { model.airDrop.send(present) }
                }
                Button("Clear", action: shelf.clear)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 8)
    }

    /// The three languages only tell one from many. A language with more forms adds
    /// a `Localizable.stringsdict` entry for "%lld files".
    static func fileCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 file") : String(localized: "\(count) files")
    }

    private var tiles: some View {
        HStack(spacing: 6) {
            ForEach(shelf.items) { item in
                ShelfTile(item: item, isMissing: shelf.missing.contains(item.id), model: model)
            }
        }
    }

    private var dropZones: some View {
        HStack(spacing: Self.zoneSpacing) {
            zone(.shelf, symbol: "tray.and.arrow.down.fill",
                 title: shelf.isFull ? String(localized: "Shelf is full") : String(localized: "Keep on shelf"))
            if model.dragOffersAirDrop {
                zone(.airDrop, symbol: "dot.radiowaves.left.and.right", title: "AirDrop")
                    .frame(width: Self.airDropWidth)
            }
        }
    }

    private func zone(_ target: DropTarget, symbol: String, title: String) -> some View {
        let isTarget = model.dropTarget == target
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20))
            Text(title).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(.white.opacity(isTarget ? 1 : 0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.white.opacity(isTarget ? 0.18 : 0.06)))
        .overlay(shape.strokeBorder(Color.white.opacity(isTarget ? 0.6 : 0.2),
                                    style: StrokeStyle(lineWidth: 1, dash: isTarget ? [] : [4, 4])))
        .scaleEffect(isTarget && !reduceMotion ? 1.02 : 1)
        .animation(.notchDrop, value: isTarget)
    }
}

private struct ShelfTile: View {
    static let size = CGSize(width: 76, height: 78)

    let item: ShelfItem
    let isMissing: Bool
    let model: NotchViewModel
    @State private var thumbnail: NSImage?
    @State private var isHovered = false

    private var icon: NSImage {
        // Sample rows don't exist on disk, so snapshots draw the icon of their type.
        Snapshot.isRendering
            ? Snapshot.flattened(NSWorkspace.shared.icon(for: UTType(filenameExtension: item.url.pathExtension) ?? .data))
            : NSWorkspace.shared.icon(forFile: item.path)
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: thumbnail ?? icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
            Text(item.name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.white.opacity(0.7))
        }
        .opacity(isMissing ? 0.35 : 1)
        .padding(.horizontal, 4)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(isHovered ? 0.08 : 0)))
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .frame(width: TileMouseView.removeSide, height: TileMouseView.removeSide)
            }
        }
        .overlay {
            if !Snapshot.isRendering {
                TileMouse(item: item, isMissing: isMissing, image: thumbnail, model: model) { isHovered = $0 }
            }
        }
        .task(id: "\(isMissing) \(item.path)") {
            if !Snapshot.isRendering, !isMissing { thumbnail = await Thumbnails.load(item.url) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMissing ? String(localized: "\(item.name), missing") : item.name)
        .accessibilityAction { if !isMissing { NSWorkspace.shared.open(item.url) } }
        .accessibilityAction(named: Text("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        .accessibilityAction(named: "AirDrop") { if !isMissing { model.airDrop.send([item.url]) } }
        .accessibilityAction(named: Text("Remove")) { model.shelf.remove(item.id) }
    }
}

/// Quick Look previews, made off the main thread and kept until the file changes.
@MainActor
private enum Thumbnails {
    private static let cache = NSCache<NSString, NSImage>()

    static func load(_ url: URL) async -> NSImage? {
        let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(url.path) \(changed?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 52, height: 52),
                                                   scale: 2, representationTypes: .thumbnail)
        guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

private struct TileMouse: NSViewRepresentable {
    let item: ShelfItem
    let isMissing: Bool
    let image: NSImage?
    let model: NotchViewModel
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> TileMouseView { TileMouseView() }

    func updateNSView(_ view: TileMouseView, context: Context) {
        view.item = item
        view.isMissing = isMissing
        view.image = image
        view.model = model
        view.onHover = onHover
        view.toolTip = item.name
    }
}

/// The mouse on one tile. AppKit, because only a dragging source can limit a
/// drag to copying, so that Finder never moves the original.
private final class TileMouseView: NSView, NSDraggingSource, NSMenuDelegate {
    static let removeSide: CGFloat = 20

    var item: ShelfItem?
    var isMissing = false
    var image: NSImage?
    weak var model: NotchViewModel?
    var onHover: (Bool) -> Void = { _ in }
    private var pressed: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            pressed = event
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, let item, !isMissing,
              hypot(event.locationInWindow.x - pressed.locationInWindow.x,
                    event.locationInWindow.y - pressed.locationInWindow.y) > 3 else { return }
        self.pressed = nil
        let dragged = NSDraggingItem(pasteboardWriter: item.url as NSURL)
        let origin = convert(pressed.locationInWindow, from: nil)
        dragged.setDraggingFrame(NSRect(x: origin.x - 26, y: origin.y - 26, width: 52, height: 52),
                                 contents: image ?? NSWorkspace.shared.icon(forFile: item.path))
        model?.isDraggingFromShelf = true
        beginDraggingSession(with: [dragged], event: pressed, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil, let item else { return }
        pressed = nil
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        let fromTop = isFlipped ? point.y : bounds.maxY - point.y
        if point.x >= bounds.maxX - Self.removeSide, fromTop <= Self.removeSide {
            model?.shelf.remove(item.id)
        } else if event.clickCount == 2, !isMissing {
            NSWorkspace.shared.open(item.url)
        }
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        model?.isDraggingFromShelf = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        func add(_ title: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        if !isMissing, let item {
            add(String(localized: "Open"), #selector(open))
            add(String(localized: "Show in Finder"), #selector(reveal))
            if AirDrop.canSend([item.url]) { add("AirDrop", #selector(send)) }
        }
        add(String(localized: "Remove"), #selector(removeItem))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) { model?.isShelfMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) { model?.isShelfMenuOpen = false }

    @objc private func open() { if let item { NSWorkspace.shared.open(item.url) } }
    @objc private func reveal() { if let item { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } }
    @objc private func send() { if let item { model?.airDrop.send([item.url]) } }
    @objc private func removeItem() { if let item { model?.shelf.remove(item.id) } }
}

private struct DropCatcher: NSViewRepresentable {
    let model: NotchViewModel

    func makeNSView(context: Context) -> DropView { DropView(model: model) }
    func updateNSView(_ view: DropView, context: Context) {}
}

/// Takes dropped files for both targets; which one is decided by where the pointer is.
private final class DropView: NSView {
    private let model: NotchViewModel

    init(model: NotchViewModel) {
        self.model = model
        super.init(frame: .zero)
        registerForDraggedTypes(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
                                + [.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    /// Clicks go through to the tiles unless something is being dragged.
    override func hitTest(_ point: NSPoint) -> NSView? { model.isFileDrag ? super.hitTest(point) : nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { model.dropTarget = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.endFileDrag() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        // Decided again here, in case the drag was already marked as over.
        guard !update(sender).isEmpty, let target = model.dropTarget else { return false }
        return model.drop(sender.draggingPasteboard, on: target)
    }

    private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Our own tiles are not dropped back.
        guard !model.isDraggingFromShelf, sender.draggingSourceOperationMask.contains(.copy),
              sender.draggingPasteboard.carriesFiles else { return [] }
        if !model.isFileDrag { model.beginFileDrag(sender.draggingPasteboard) }
        let x = convert(sender.draggingLocation, from: nil).x
        let airDropEdge = bounds.width - ShelfTabView.airDropWidth - ShelfTabView.zoneSpacing / 2
        let target: DropTarget = model.dragOffersAirDrop && x >= airDropEdge ? .airDrop : .shelf
        // A full shelf takes no more; files already on disk can still be sent.
        let refused = model.shelf.isFull && (target == .shelf || sender.draggingPasteboard.fileURLs.isEmpty)
        model.dropTarget = refused ? nil : target
        return refused ? [] : .copy
    }
}
