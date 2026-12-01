import CoreGraphics

/// Decides whether the on-screen window list shows a full-screen app on a display.
enum FullScreenCheck {
    /// True if a rect's left, right and bottom edges equal the screen's within 1 pt and
    /// its top edge is within 1 pt of the screen top or of screen top + `topInset`.
    /// Native full-screen windows on notched Macs sit below the notch, hence the inset
    /// (`safeAreaInsets.top`; 0 on displays without a notch). Both inputs use CoreGraphics
    /// global coordinates (origin top-left of the main display).
    static func covers(windowBounds: [CGRect], screenBounds: CGRect, topInset: CGFloat) -> Bool {
        windowBounds.contains { r in
            abs(r.minX - screenBounds.minX) <= 1 && abs(r.maxX - screenBounds.maxX) <= 1
                && abs(r.maxY - screenBounds.maxY) <= 1
                && (abs(r.minY - screenBounds.minY) <= 1
                    || abs(r.minY - (screenBounds.minY + topInset)) <= 1)
        }
    }

    /// True if any menu bar window rect intersects the top strip of `screenBounds`
    /// and is at least 90 % as wide as the screen (narrow status items don't count).
    /// In a full-screen Space the menu bar window is not on screen, which tells a
    /// full-screen window apart from a maximized one with identical bounds.
    static func menuBarVisible(menuBarBounds: [CGRect], screenBounds: CGRect) -> Bool {
        let strip = CGRect(x: screenBounds.minX, y: screenBounds.minY,
                           width: screenBounds.width, height: 10)
        return menuBarBounds.contains { $0.width >= screenBounds.width * 0.9 && $0.intersects(strip) }
    }
}
