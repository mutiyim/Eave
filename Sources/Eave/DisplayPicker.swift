import CoreGraphics

/// Chooses which display the island lives on. Pure, so it can be tested
/// without real screens.
struct DisplayPicker {
    /// - Parameters:
    ///   - screenIDs: ordered like `NSScreen.screens` (first = main display).
    ///   - pointerScreenID: display under the pointer, if known.
    ///   - currentID: display the island is on now, if any.
    static func pick(mode: DisplayMode,
                     screenIDs: [CGDirectDisplayID],
                     pointerScreenID: CGDirectDisplayID?,
                     currentID: CGDirectDisplayID?) -> CGDirectDisplayID? {
        guard let first = screenIDs.first else { return nil }
        switch mode {
        case .main:
            return first
        case .active:
            if let pointer = pointerScreenID, screenIDs.contains(pointer) { return pointer }
            if let current = currentID, screenIDs.contains(current) { return current }
            return first
        }
    }
}
