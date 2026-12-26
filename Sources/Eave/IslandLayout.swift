import AppKit

/// Measures the closed island's texts, so its size follows from what they need
/// and the width in Settings is only where it starts.
enum IslandLayout {
    static let stripFont = rounded(13, .semibold)
    static let bodyFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let bannerTitleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let bannerSubtitleFont = NSFont.systemFont(ofSize: 11)

    /// Part of each side that stays empty: 10 pt lie behind the camera housing, 4 pt are a gap.
    static let sideInset: CGFloat = 14
    static let badgeWidth: CGFloat = 20
    /// App icon and gap before a notification's title.
    static let iconWidth: CGFloat = 26
    static let bannerPadding: CGFloat = 16
    static let bannerWidths: ClosedRange<CGFloat> = 320...420
    /// Height below the notch for a title and one line, and for each further line.
    static let bannerHeight: CGFloat = 44
    static let bannerLineHeight: CGFloat = 14

    /// Digits count as zeros, so a countdown doesn't change the island's width every second.
    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        let steady = String(text.prefix(300).map { $0.isASCII && $0.isNumber ? "0" : $0 })
        return ceil((steady as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    /// Whether both texts can stand beside the notch in full.
    static func fitsBesideNotch(title: String, body: String, side: CGFloat, hasBadge: Bool) -> Bool {
        let room = side - sideInset
        return !title.contains(where: \.isNewline) && !body.contains(where: \.isNewline)
            && iconWidth + width(title, stripFont) + (hasBadge ? badgeWidth : 0) <= room
            && width(body, bodyFont) <= room
    }

    /// Size of the area for a banner: as wide as its texts need, within limits.
    /// `strip` is the width of the row beside the notch.
    static func banner(title: String, subtitle: String, strip: CGFloat, maxLines: Int) -> (width: CGFloat, lines: Int) {
        let subtitleWidth = width(subtitle, bannerSubtitleFont)
        let needed = max(width(title, bannerTitleFont), subtitleWidth) + 2 * bannerPadding
        let result = max(strip, min(max(needed, bannerWidths.lowerBound), bannerWidths.upperBound))
        return (result, subtitleWidth + 2 * bannerPadding > result ? maxLines : 1)
    }

    private static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
    }
}
