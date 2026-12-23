// Draws the LocalFlow icon. Only needed when the design changes:
//   swift scripts/make-icon.swift && iconutil -c icns build/AppIcon.iconset -o scripts/AppIcon.icns
// build/Mark.png is the sound wave alone, for the iPhone app's icon.
import AppKit

/// Five bars on a 64-point grid: x of the center, height.
let bars: [(x: CGFloat, height: CGFloat)] = [(8, 14), (20, 34), (32, 54), (44, 28), (56, 14)]

func drawMark(in rect: CGRect) {
    let s = rect.width / 64
    for bar in bars {
        (bar.x == 32 ? NSColor(srgbRed: 1, green: 0.58, blue: 0, alpha: 1) : .white).setFill()
        let r = CGRect(
            x: rect.minX + (bar.x - 3.5) * s, y: rect.midY - bar.height / 2 * s, width: 7 * s, height: bar.height * s)
        NSBezierPath(roundedRect: r, xRadius: 3.5 * s, yRadius: 3.5 * s).fill()
    }
}

func png(_ size: Int, to path: String, draw: (CGFloat) -> Void) throws {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw(CGFloat(size))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func drawIcon(_ side: CGFloat) {
    // Apple's grid: an 824-point tile on a 1024-point canvas.
    let s = side / 1024
    let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 186 * s, yRadius: 186 * s)
    NSGradient(
        starting: NSColor(srgbRed: 0.04, green: 0.09, blue: 0.16, alpha: 1),
        ending: NSColor(srgbRed: 0.10, green: 0.27, blue: 0.42, alpha: 1))!.draw(in: shape, angle: 90)
    drawMark(in: tile.insetBy(dx: 190 * s, dy: 190 * s))
}

let folder = "build/AppIcon.iconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size, to: "\(folder)/icon_\(size)x\(size).png", draw: drawIcon)
    try png(size * 2, to: "\(folder)/icon_\(size)x\(size)@2x.png", draw: drawIcon)
}
try png(1024, to: "build/Mark.png") { drawMark(in: CGRect(x: 0, y: 0, width: $0, height: $0)) }
