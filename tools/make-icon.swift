// Draws the app icon. Usage: swift tools/make-icon.swift <folder.iconset>
import AppKit

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (points, factor) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * factor, s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s)
    }
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.30, blue: 0.48, alpha: 1), ending: NSColor(srgbRed: 0.36, green: 0.76, blue: 0.80, alpha: 1))!
        .draw(in: box(100, 100, 824, 824, 186), angle: 90)
    NSColor.white.withAlphaComponent(0.28).setFill()
    box(190, 250, 644, 220, 76).fill()
    for (x, size, color) in [(232.0, 140.0, NSColor.systemOrange), (402.0, 220.0, NSColor.white), (652.0, 140.0, NSColor.systemYellow)] {
        color.setFill()
        box(x, 290, size, size, size * 0.26).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"))
}
