import AppKit
import XCTest
@testable import Eave

final class ArtworkPaletteTests: XCTestCase {
    private func image(size: NSSize = NSSize(width: 64, height: 64), fills: [(NSRect, NSColor)]) -> NSImage {
        NSImage(size: size, flipped: false) { _ in
            for (rect, color) in fills {
                color.setFill()
                rect.fill()
            }
            return true
        }
    }

    private func solid(_ color: NSColor, size: NSSize = NSSize(width: 64, height: 64)) -> NSImage {
        image(size: size, fills: [(NSRect(origin: .zero, size: size), color)])
    }

    private func hue(_ color: NSColor) -> CGFloat {
        (color.usingColorSpace(.deviceRGB) ?? color).hueComponent
    }

    private func brightness(_ color: NSColor) -> CGFloat {
        (color.usingColorSpace(.deviceRGB) ?? color).brightnessComponent
    }

    private func isRed(_ hue: CGFloat) -> Bool { hue < 0.03 || hue > 0.97 }

    func testSolidRed() {
        let colors = ArtworkPalette.colors(from: solid(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)))
        XCTAssertEqual(colors.count, 1)
        XCTAssertTrue(isRed(hue(colors[0])))
        XCTAssertGreaterThanOrEqual(brightness(colors[0]), 0.65)
    }

    func testGreyIsEmpty() {
        XCTAssertEqual(ArtworkPalette.colors(from: solid(NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))), [])
    }

    func testBlackIsEmpty() {
        XCTAssertEqual(ArtworkPalette.colors(from: solid(.black)), [])
    }

    func testTwoHalves() {
        let img = image(fills: [
            (NSRect(x: 0, y: 0, width: 32, height: 64), NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)),
            (NSRect(x: 32, y: 0, width: 32, height: 64), NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
        ])
        let colors = ArtworkPalette.colors(from: img)
        XCTAssertEqual(colors.count, 2)
        let hues = colors.map(hue)
        XCTAssertTrue(hues.contains(where: isRed))
        XCTAssertTrue(hues.contains(where: { abs($0 - 0.66) < 0.03 }))
    }

    func testDarkColorLifted() {
        let colors = ArtworkPalette.colors(from: solid(NSColor(hue: 0.33, saturation: 0.8, brightness: 0.3, alpha: 1)))
        XCTAssertEqual(colors.count, 1)
        XCTAssertGreaterThanOrEqual(brightness(colors[0]), 0.65)
    }

    func testAtMostFour() {
        let stripe: CGFloat = 64.0 / 6
        let fills = (0..<6).map { i in
            (NSRect(x: CGFloat(i) * stripe, y: 0, width: stripe, height: 64),
             NSColor(hue: CGFloat(i) / 6, saturation: 1, brightness: 1, alpha: 1))
        }
        let colors = ArtworkPalette.colors(from: image(fills: fills))
        XCTAssertGreaterThan(colors.count, 0)
        XCTAssertLessThanOrEqual(colors.count, 4)
    }

    func testTinyImage() {
        let colors = ArtworkPalette.colors(
            from: solid(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), size: NSSize(width: 1, height: 1)))
        XCTAssertEqual(colors.count, 1)
    }
}
