// Draws the Eave app icon (an island hanging from the top edge, with a drop of
// light falling from it) at every size macOS needs and builds AppIcon.icns.
//
//   swift scripts/make-icon.swift
//
// Output: Resources/AppIcon.icns and docs/logo.png
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

/// Draws the icon into a 1024×1024 canvas (top-left origin), scaled to `size`.
func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let pixels = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.translateBy(x: 0, y: size)
    cg.scaleBy(x: size / 1024, y: -size / 1024) // 1024-unit canvas, y grows downward

    // macOS icon grid: 824×824 body centred on the canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    // Shadow under the tile, like system icons.
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.35).cgColor)
    color(0x1B1E27).setFill()
    squircle.fill()
    cg.restoreGState()

    // Background: deep blue-grey, slightly lighter at the top.
    cg.saveGState()
    squircle.addClip()
    NSGradient(starting: color(0x101218), ending: color(0x2A2F3D))!
        .draw(in: body, angle: -90)

    // Faint amber glow where the drop will land.
    let glow = NSGradient(colors: [color(0xF5A524, 0.22), color(0xF5A524, 0)])!
    glow.draw(fromCenter: CGPoint(x: 512, y: 800), radius: 0,
              toCenter: CGPoint(x: 512, y: 800), radius: 300, options: [])

    // The island, flush with the top edge.
    let island = NSBezierPath(roundedRect: CGRect(x: 322, y: 40, width: 380, height: 196),
                              xRadius: 98, yRadius: 98)
    color(0x000000).setFill()
    island.fill()
    // A thin highlight on the island's lower edge, so it reads on dark backgrounds.
    cg.saveGState()
    island.addClip()
    color(0xFFFFFF, 0.08).setStroke()
    let rim = NSBezierPath(roundedRect: CGRect(x: 324, y: 38, width: 376, height: 196), xRadius: 96, yRadius: 96)
    rim.lineWidth = 6
    rim.stroke()
    cg.restoreGState()
    cg.restoreGState()

    // The drop: a teardrop whose tip sits just under the island.
    let tip = CGPoint(x: 512, y: 300)
    let center = CGPoint(x: 512, y: 600)
    let radius: CGFloat = 150
    let drop = NSBezierPath()
    drop.move(to: tip)
    drop.curve(to: CGPoint(x: center.x + radius, y: center.y),
               controlPoint1: CGPoint(x: 540, y: 380),
               controlPoint2: CGPoint(x: center.x + radius, y: center.y - 90))
    drop.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 180, clockwise: false)
    drop.curve(to: tip,
               controlPoint1: CGPoint(x: center.x - radius, y: center.y - 90),
               controlPoint2: CGPoint(x: 484, y: 380))
    drop.close()

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: color(0xF28A1A, 0.45).cgColor)
    color(0xF5A524).setFill()
    drop.fill()
    cg.restoreGState()

    cg.saveGState()
    drop.addClip()
    NSGradient(starting: color(0xFFC95C), ending: color(0xEE7A12))!
        .draw(in: CGRect(x: center.x - radius, y: tip.y, width: radius * 2, height: center.y + radius - tip.y), angle: -90)
    cg.restoreGState()

    // Highlight on the drop.
    color(0xFFFFFF, 0.55).setFill()
    NSBezierPath(ovalIn: CGRect(x: 432, y: 548, width: 46, height: 70)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func png(_ rep: NSBitmapImageRep) -> Data { rep.representation(using: .png, properties: [:])! }

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Eave.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try png(drawIcon(size: CGFloat(points))).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(drawIcon(size: CGFloat(points * 2))).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let resources = root.appendingPathComponent("Resources")
let docs = root.appendingPathComponent("docs")
try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
try png(drawIcon(size: 1024)).write(to: docs.appendingPathComponent("logo.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote Resources/AppIcon.icns and docs/logo.png")
