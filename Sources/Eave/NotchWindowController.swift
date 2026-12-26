import AppKit
import Combine
import SwiftUI

/// Borderless panel that can take clicks without activating the app.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the floating panel pinned to the notch and turns mouse movement, clicks
/// and trackpad swipes into actions. While collapsed, the panel ignores the mouse so the menu
/// bar underneath keeps working.
@MainActor
final class NotchWindowController {
    private let model: NotchViewModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var recheckWork: DispatchWorkItem?
    /// Orders the panel out once the island has retracted.
    private var hideWork: DispatchWorkItem?
    private var opening = IslandOpening()
    private let hotKeys = HotKeys()
    private var swipe = SwipeRecognizer()
    /// Where the current swipe started, decided when the fingers begin to move.
    private var swipeOnIsland = false
    private var swipeOverList = false
    private var swipeOverRow = false
    private var fileDrag = FileDrag(changeCount: NSPasteboard(name: .drag).changeCount)
    private var cancellables = Set<AnyCancellable>()

    /// The panel is always big enough for the expanded island plus room for its shadow.
    private static let panelSize = CGSize(width: NotchViewModel.panelWidth,
                                          height: NotchViewModel.expandedSize.height + 40)

    init(model: NotchViewModel) {
        self.model = model
        panel = NotchPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true

        let hosting = NSHostingView(rootView: NotchView(model: model))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: Self.panelSize)
        panel.contentView = hosting

        model.$isExpanded
            .removeDuplicates()
            .sink { [weak self] expanded in self?.panel.ignoresMouseEvents = !expanded }
            .store(in: &cancellables)

        model.$isExpanded
            .removeDuplicates()
            .filter { !$0 }
            .sink { [weak self] _ in
                self?.opening.closed()
                self?.hotKeys.setEnabled(false, HotKeys.Key.whileOpen)
            }
            .store(in: &cancellables)

        hotKeys.onPress = { [weak self] in self?.pressed($0) }
        model.settings.$keyboardShortcut
            .sink { [weak self] in self?.hotKeys.setEnabled($0, [.toggle]) }
            .store(in: &cancellables)
        model.settings.$microphoneShortcut
            .sink { [weak self] in self?.hotKeys.setEnabled($0, [.microphone]) }
            .store(in: &cancellables)

        model.settings.$displayMode
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                guard let self else { return }
                // Adopt the pointer's screen only when collapsed; otherwise the
                // dwell timer handles it on a later mouse move.
                self.reposition(adoptPointer: mode == .active && !self.model.isExpanded)
            }
            .store(in: &cancellables)

        model.settings.$hideInFullScreen
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshFullScreen() }
            .store(in: &cancellables)

        let workspace = NSWorkspace.shared.notificationCenter
        // The full-screen transition animates; check again once it settles.
        let refreshNowAndLater: () -> Void = { [weak self] in
            guard let self else { return }
            self.refreshFullScreen()
            self.recheckWork?.cancel()
            self.schedule(&self.recheckWork, after: 0.6) { [weak self] in
                self?.recheckWork = nil
                self?.refreshFullScreen()
            }
        }
        workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { _ in refreshNowAndLater() }
            .store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { _ in refreshNowAndLater() }
            .store(in: &cancellables)
    }

    func show() {
        reposition()
        if !model.isHiddenForFullScreen { panel.orderFrontRegardless() }
        installMouseMonitors()
    }

    /// Display the island is on now; used to keep it put across screen changes
    /// and to look up that display's state.
    private(set) var currentDisplayID: CGDirectDisplayID?

    /// Frame of the chosen screen, cached so mouse moves don't look up screens.
    private var screenFrame: NSRect = .zero

    private var moveWork: DispatchWorkItem?
    private var moveCandidate: CGDirectDisplayID?

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private static func pointerScreenID() -> CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }.flatMap(displayID(of:))
    }

    /// Re-places the panel and re-measures the notch. Keeps the current display
    /// while it exists; only `adoptPointer` lets the pointer's screen win.
    /// Uses the real notch if the screen has one, a virtual one otherwise.
    func reposition(adoptPointer: Bool = false) {
        let screens = NSScreen.screens
        let ids = screens.compactMap(Self.displayID(of:))
        let id = DisplayPicker.pick(mode: model.settings.displayMode,
                                    screenIDs: ids,
                                    pointerScreenID: adoptPointer ? Self.pointerScreenID() : nil,
                                    currentID: currentDisplayID)
        guard let id, let screen = screens.first(where: { Self.displayID(of: $0) == id }) else { return }
        currentDisplayID = id
        cancelPendingMove()
        screenFrame = screen.frame
        model.updateNotchSize(Self.notchSize(of: screen))
        let frame = screen.frame
        let origin = NSPoint(x: frame.midX - Self.panelSize.width / 2,
                             y: frame.maxY - Self.panelSize.height)
        panel.setFrame(NSRect(origin: origin, size: Self.panelSize), display: true)
        refreshFullScreen()
    }

    // MARK: - Full screen

    /// Hides the island while the frontmost app has a full-screen window on
    /// the island's display. Services keep running so state stays current.
    private func refreshFullScreen() {
        setHidden(computeFullScreen())
    }

    private func computeFullScreen() -> Bool {
        guard model.settings.hideInFullScreen else { return false }
        // Eave itself in front (e.g. its Settings window): keep the current state.
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return model.isHiddenForFullScreen
        }
        guard let displayID = currentDisplayID,
              let app = NSWorkspace.shared.frontmostApplication,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let pid = Int(app.processIdentifier)
        // The menu bar is a "MenuBarAgent" window at the status-window layer on recent
        // macOS (main-menu layer on older ones). Narrow status items are filtered by width.
        let menuLayers = [Int(CGWindowLevelForKey(.mainMenuWindow)), Int(CGWindowLevelForKey(.statusWindow))]
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        func rect(_ window: [String: Any]) -> CGRect? {
            guard let dict = window[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: dict as CFDictionary)
        }
        let bounds = info.compactMap { w -> CGRect? in
            guard (w[kCGWindowOwnerPID as String] as? Int) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            return rect(w)
        }
        let menuBars = info.compactMap { w -> CGRect? in
            guard let layer = w[kCGWindowLayer as String] as? Int, menuLayers.contains(layer),
                  (w[kCGWindowOwnerPID as String] as? Int) != ownPID else { return nil }
            return rect(w)
        }
        let screenBounds = CGDisplayBounds(displayID)
        let inset = NSScreen.screens.first { Self.displayID(of: $0) == displayID }?.safeAreaInsets.top ?? 0
        return FullScreenCheck.covers(windowBounds: bounds, screenBounds: screenBounds, topInset: inset)
            && !FullScreenCheck.menuBarVisible(menuBarBounds: menuBars, screenBounds: screenBounds)
    }

    private func setHidden(_ hidden: Bool) {
        guard model.isHiddenForFullScreen != hidden else { return }
        hideWork?.cancel()
        hideWork = nil
        // Order front first, so growing back is visible.
        if !hidden { panel.orderFrontRegardless() }
        model.setHiddenForFullScreen(hidden)
        if hidden {
            expandWork?.cancel()
            expandWork = nil
            collapseWork?.cancel()
            collapseWork = nil
            if model.isExpanded { model.isExpanded = false }
            model.airDrop.isSending = false
            model.isDraggingFromShelf = false
            setSwipeHint(.zero)
            schedule(&hideWork, after: Motion.retractDuration) { [weak self] in
                self?.hideWork = nil
                self?.panel.orderOut(nil)
            }
        }
    }

    private func cancelPendingMove() {
        moveWork?.cancel()
        moveWork = nil
        moveCandidate = nil
    }

    /// In active-display mode, follow the pointer to another screen after it
    /// has rested there for 0.5 s. Never moves while expanded.
    private func followPointerIfNeeded() {
        guard model.settings.displayMode == .active, !model.isExpanded,
              let pointerID = Self.pointerScreenID(), pointerID != currentDisplayID else {
            cancelPendingMove()
            return
        }
        guard moveCandidate != pointerID else { return }
        cancelPendingMove()
        moveCandidate = pointerID
        schedule(&moveWork, after: 0.5) { [weak self] in
            guard let self else { return }
            let stillThere = Self.pointerScreenID() == self.moveCandidate
            self.moveWork = nil
            self.moveCandidate = nil
            if stillThere, !self.model.isExpanded { self.reposition(adoptPointer: true) }
        }
    }

    static func notchSize(of screen: NSScreen) -> CGSize {
        let top = screen.safeAreaInsets.top
        if top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return CGSize(width: width, height: top)
        }
        // No notch: draw a notch-sized pill under the menu bar edge.
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return CGSize(width: 190, height: max(menuBar, 24))
    }

    // MARK: - Pointer handling

    private func installMouseMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            switch event.type {
            case .scrollWheel: self?.scrolled(event)
            case .leftMouseDown:
                self?.fileDrag.reset(changeCount: NSPasteboard(name: .drag).changeCount)
                self?.clicked()
            case .leftMouseDragged:
                self?.trackFileDrag()
                self?.mouseMoved()
            case .leftMouseUp:
                self?.fileDrag.reset(changeCount: NSPasteboard(name: .drag).changeCount)
                // The drop may still be on its way.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.model.endFileDrag() }
                self?.mouseMoved()
            default:
                // A plain move: no button is down, whatever we may have missed.
                if NSEvent.pressedMouseButtons == 0 {
                    self?.model.endFileDrag()
                    self?.model.isDraggingFromShelf = false
                }
                self?.mouseMoved()
            }
        }
        // Global for the collapsed island (the panel ignores the mouse), local for the open one.
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: handler) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { event in
            handler(event)
            return event
        }) {
            monitors.append(local)
        }
    }

    /// Area (in screen coordinates) that counts as "hovering the island".
    private func hotRect() -> NSRect {
        guard screenFrame != .zero else { return .zero }
        let size = model.shapeSize
        let rect = NSRect(x: screenFrame.midX - size.width / 2,
                          y: screenFrame.maxY - size.height,
                          width: size.width,
                          height: size.height + 4)
        // A little slack so the island doesn't flicker on its edges.
        return model.isExpanded ? rect.insetBy(dx: -14, dy: -14) : rect.insetBy(dx: -6, dy: -4)
    }

    /// A click on the notch or the compact island opens it, in both modes. No
    /// slack around it: the menu bar next to it is not ours.
    private func clicked() {
        // A pinned island ignores the pointer leaving, but a click elsewhere closes it.
        if model.isExpanded, opening.isPinned, !hotRect().contains(NSEvent.mouseLocation) {
            setExpanded(false)
            return
        }
        guard !model.isExpanded, !model.isHiddenForFullScreen, screenFrame != .zero else { return }
        let size = model.shapeSize
        let island = NSRect(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height,
                            width: size.width, height: size.height + 4)
        guard island.contains(NSEvent.mouseLocation) else { return }
        expandWork?.cancel()
        setExpanded(true)
    }

    /// The collapsed panel ignores the mouse, so a file drag is noticed here
    /// and the island opens before the pointer gets there.
    private func trackFileDrag() {
        guard model.settings.fileShelf, !model.isHiddenForFullScreen, !model.isDraggingFromShelf,
              NSEvent.pressedMouseButtons != 0 else { return }
        let pasteboard = NSPasteboard(name: .drag)
        guard fileDrag.isUnderWay(changeCount: pasteboard.changeCount, hasFiles: { pasteboard.carriesFiles })
        else { return }
        model.beginFileDrag(pasteboard)
        let near = model.isExpanded ? hotRect()
            : hotRect().insetBy(dx: -60, dy: -(model.notchSize.height + 20))
        guard near.contains(NSEvent.mouseLocation) else { return }
        expandWork?.cancel()
        if !model.isExpanded {
            setExpanded(true, tab: .shelf)
        } else if model.tab != .shelf {
            withAnimation(.notchTab) { model.tab = .shelf }
        }
    }

    private func mouseMoved() {
        followPointerIfNeeded()
        guard !model.isHiddenForFullScreen else { return }
        let inside = hotRect().contains(NSEvent.mouseLocation)

        if model.isExpanded {
            // Keep the island open while a button is held, e.g. while scrubbing
            // the progress bar and the pointer drifts outside.
            if opening.staysOpen(inside: inside) || NSEvent.pressedMouseButtons != 0 || model.holdsIslandOpen {
                collapseWork?.cancel()
                collapseWork = nil
            } else if collapseWork == nil {
                schedule(&collapseWork, after: 0.25) { [weak self] in
                    guard let self else { return }
                    if self.model.holdsIslandOpen { self.collapseWork = nil } else { self.setExpanded(false) }
                }
            }
        } else if !model.isFileDrag {
            if let delay = opening.pointerMoved(inside: inside, mode: model.settings.openMode,
                                                delay: model.settings.openingDelay) {
                if expandWork == nil {
                    schedule(&expandWork, after: delay) { [weak self] in self?.setExpanded(true) }
                }
            } else {
                expandWork?.cancel()
                expandWork = nil
            }
        }
    }

    // MARK: - Keyboard

    private func pressed(_ key: HotKeys.Key) {
        switch key {
        case .toggle where !model.isExpanded:
            expandWork?.cancel()
            setExpanded(true, byKeyboard: true)
            // Not if the island is hidden for a full-screen app and stayed shut.
            if model.isExpanded { hotKeys.setEnabled(true, HotKeys.Key.whileOpen) }
        case .toggle, .close:
            // The pointer may be resting on the island; don't let it reopen.
            opening.holdShut()
            collapseWork?.cancel()
            setExpanded(false)
        case .previousTab, .nextTab:
            guard let index = model.tabs.firstIndex(of: model.tab) else { return }
            let next = index + (key == .nextTab ? 1 : -1)
            guard model.tabs.indices.contains(next) else { return }
            withAnimation(.notchTab) { model.tab = model.tabs[next] }
        case .action:
            model.performTabAction()
        case .microphone:
            model.toggleMicrophone()
        }
    }

    // MARK: - Swipes

    private func scrolled(_ event: NSEvent) {
        guard model.settings.swipeGestures, !model.isHiddenForFullScreen else { return }
        let input = SwipeInput(event)
        if input.phase == .began, !input.isMomentum {
            swipeOnIsland = hotRect().contains(NSEvent.mouseLocation)
            let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
            swipeOverList = model.isExpanded && panel.contentView?.hasScrollableList(at: point) == true
            swipeOverRow = model.isExpanded && panel.contentView?.hasScrollableList(at: point, sideways: true) == true
            // Don't let a pending hover open the island in the middle of the gesture.
            if swipeOnIsland {
                expandWork?.cancel()
                expandWork = nil
            }
        }
        guard swipeOnIsland else { return }
        let direction = swipe.handle(input)
        if let direction, let action = swipeAction(direction) { perform(action) }

        var hint = CGSize.zero
        if !model.isExpanded, let pull = swipe.pull, swipeAction(pull.direction) != nil {
            hint = Motion.swipeHint(pull.direction, progress: pull.progress, reduced: Motion.isReduced)
        }
        setSwipeHint(hint)
    }

    private func swipeAction(_ direction: SwipeDirection) -> SwipeAction? {
        var track: NowPlaying?
        switch model.compactActivity {
        case .media, .trackChange: track = model.media.nowPlaying
        default: break
        }
        return SwipeAction(direction, isExpanded: model.isExpanded, tab: model.tab,
                           track: track, overList: swipeOverList, overRow: swipeOverRow, tabs: model.tabs)
    }

    private func perform(_ action: SwipeAction) {
        if action.holdsIslandShut {
            opening.holdShut()
            expandWork?.cancel()
            expandWork = nil
        }
        switch action {
        case .nextTrack: model.media.nextTrack()
        case .previousTrack: model.media.previousTrack()
        case .open:
            setExpanded(true) // has its own haptic
            return
        case .close:
            collapseWork?.cancel()
            setExpanded(false)
        case .show(let tab):
            withAnimation(.notchTab) { model.tab = tab }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func setSwipeHint(_ hint: CGSize) {
        guard model.swipeHint != hint else { return }
        withAnimation(.notchSwipeHint) { model.swipeHint = hint }
    }

    private func schedule(_ slot: inout DispatchWorkItem?, after delay: TimeInterval, _ action: @escaping () -> Void) {
        let work = DispatchWorkItem(block: action)
        slot = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func setExpanded(_ expanded: Bool, tab: NotchViewModel.Tab? = nil, byKeyboard: Bool = false) {
        expandWork = nil
        collapseWork = nil
        guard model.isExpanded != expanded, !(expanded && model.isHiddenForFullScreen) else { return }
        if !expanded {
            // In case AirDrop or a drag never reported back: closing lets go.
            model.airDrop.isSending = false
            model.isDraggingFromShelf = false
        }
        if expanded {
            opening.opened(byKeyboard: byKeyboard)
            // Opening for a drag leaves a waiting notification alone.
            if let tab { model.tab = tab } else { model.prepareForExpand() }
        }
        withAnimation(expanded ? .notchOpen : .notchClose) { model.isExpanded = expanded }
        if expanded {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }
}
