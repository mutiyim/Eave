import AppKit

/// Picks up to four vivid tones from an album cover, for the equalizer bars.
enum ArtworkPalette {
    private static let side = 32
    private static let hueBuckets = 12
    private static let maxColors = 4
    private static let minPixelBrightness: CGFloat = 0.15
    private static let minPixelSaturation: CGFloat = 0.15
    private static let keepRatio: CGFloat = 0.10
    private static let minBrightness: CGFloat = 0.65
    private static let maxSaturation: CGFloat = 0.9

    private struct Bucket {
        var weight: CGFloat = 0
        var count: CGFloat = 0
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
    }

    /// Returns 0...4 colors ordered by weight, or `[]` for greyscale or dark covers.
    static func colors(from image: NSImage) -> [NSColor] {
        guard let pixels = samplePixels(of: image) else { return [] }

        var buckets = [Bucket](repeating: Bucket(), count: hueBuckets)
        for i in 0..<(side * side) {
            let r = CGFloat(pixels[i * 4]) / 255
            let g = CGFloat(pixels[i * 4 + 1]) / 255
            let b = CGFloat(pixels[i * 4 + 2]) / 255
            let color = NSColor(deviceRed: r, green: g, blue: b, alpha: 1)
            let (h, s, v) = (color.hueComponent, color.saturationComponent, color.brightnessComponent)
            guard v >= minPixelBrightness, s >= minPixelSaturation else { continue }
            let index = min(Int(h * CGFloat(hueBuckets)), hueBuckets - 1)
            buckets[index].weight += s
            buckets[index].count += 1
            buckets[index].r += r
            buckets[index].g += g
            buckets[index].b += b
        }

        guard let top = buckets.map(\.weight).max(), top > 0 else { return [] }
        return buckets
            .filter { $0.count > 0 && $0.weight >= top * keepRatio }
            .sorted { $0.weight > $1.weight }
            .prefix(maxColors)
            .map { bucket in
                let mean = NSColor(deviceRed: bucket.r / bucket.count, green: bucket.g / bucket.count,
                                   blue: bucket.b / bucket.count, alpha: 1)
                return NSColor(deviceHue: mean.hueComponent,
                               saturation: min(mean.saturationComponent, maxSaturation),
                               brightness: max(mean.brightnessComponent, minBrightness),
                               alpha: 1)
            }
    }

    /// Draws the image into a 32x32 sRGB RGBA buffer, so results don't depend on the display.
    private static func samplePixels(of image: NSImage) -> [UInt8]? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? pixels : nil
    }
}
