import AppKit
// Draws the app icon: four coloured level bars on black.
let out = CommandLine.arguments[1]
for (px, name) in [(16,"16x16"),(32,"16x16@2x"),(32,"32x32"),(64,"32x32@2x"),(128,"128x128"),(256,"128x128@2x"),(256,"256x256"),(512,"256x256@2x"),(512,"512x512"),(1024,"512x512@2x")] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let s = CGFloat(px) / 1024
    NSColor.black.setFill(); NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 186 * s, yRadius: 186 * s).fill()
    for (i, (h, c)) in [(460.0, (1.0, 0.48, 0.20)), (220, (0.96, 0.40, 0.72)), (300, (0.42, 0.90, 0.96)), (380, (1.0, 0.90, 0.32))].enumerated() {
        NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: (257 + CGFloat(i) * 140) * s, y: (512 - h / 2) * s, width: 90 * s, height: h * s), xRadius: 45 * s, yRadius: 45 * s).fill()
    }
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
