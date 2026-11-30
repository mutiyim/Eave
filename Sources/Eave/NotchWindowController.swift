import AppKit
import Combine
import SwiftUI

/// Borderless panel that can take clicks without activating the app.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the floating panel pinned to the notch and turns mouse movement into
/// expand / collapse. While collapsed, the panel ignores the mouse so the menu
/// bar underneath keeps working.
@MainActor
final class NotchWindowController {
    private let model: NotchViewModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    /// The panel is always big enough for the expanded island plus room for its shadow.
    private static let panelSize = CGSize(width: NotchViewModel.expandedSize.width + 80,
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
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
        installMouseMonitors()
    }

    /// The screen with a notch, falling back to the main screen.
    private var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    /// Frame of the notch screen, cached so mouse moves don't look up screens.
    private var screenFrame: NSRect = .zero

    func reposition() {
        guard let screen = targetScreen else { return }
        screenFrame = screen.frame
        model.updateNotchSize(Self.notchSize(of: screen))
        let frame = screen.frame
        let origin = NSPoint(x: frame.midX - Self.panelSize.width / 2,
                             y: frame.maxY - Self.panelSize.height)
        panel.setFrame(NSRect(origin: origin, size: Self.panelSize), display: true)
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

    // MARK: - Hover handling

    private func installMouseMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp], handler: handler) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp], handler: { event in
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

    private func mouseMoved() {
        let inside = hotRect().contains(NSEvent.mouseLocation)

        if model.isExpanded {
            // Keep the island open while a button is held, e.g. while scrubbing
            // the progress bar and the pointer drifts outside.
            if inside || NSEvent.pressedMouseButtons != 0 {
                collapseWork?.cancel()
                collapseWork = nil
            } else if collapseWork == nil {
                schedule(&collapseWork, after: 0.25) { [weak self] in self?.setExpanded(false) }
            }
        } else {
            if inside {
                if expandWork == nil {
                    schedule(&expandWork, after: 0.08) { [weak self] in self?.setExpanded(true) }
                }
            } else {
                expandWork?.cancel()
                expandWork = nil
            }
        }
    }

    private func schedule(_ slot: inout DispatchWorkItem?, after delay: TimeInterval, _ action: @escaping () -> Void) {
        let work = DispatchWorkItem(block: action)
        slot = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func setExpanded(_ expanded: Bool) {
        expandWork = nil
        collapseWork = nil
        guard model.isExpanded != expanded else { return }
        if expanded { model.prepareForExpand() }
        withAnimation(.notchSpring) { model.isExpanded = expanded }
        if expanded {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }
}
