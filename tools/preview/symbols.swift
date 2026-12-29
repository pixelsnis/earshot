// Prints the SF Symbols the app uses, at the app's sizes and weights, as images the scene can tint.
import AppKit

let symbols: [(key: String, name: String, size: CGFloat, weight: NSFont.Weight)] = [
    ("search", "magnifyingglass", 16, .semibold), ("close", "xmark", 13, .semibold), ("undo", "arrow.uturn.backward", 13, .semibold),
    ("back", "chevron.left", 13, .semibold), ("title", "chevron.down", 12, .bold), ("out", "chevron.down", 9, .bold),
    ("seg", "chevron.down", 11, .bold), ("more", "ellipsis", 14, .bold), ("check", "checkmark", 11, .bold),
]
let scale: CGFloat = 6
var out: [String: Any] = [:]
for s in symbols {
    let image = NSImage(systemSymbolName: s.name, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: s.size, weight: s.weight))!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(image.size.width * scale)), pixelsHigh: Int(ceil(image.size.height * scale)),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
    out[s.key] = ["w": image.size.width, "h": image.size.height, "src": "data:image/png;base64," + rep.representation(using: .png, properties: [:])!.base64EncodedString()]
}
print(String(data: try JSONSerialization.data(withJSONObject: out, options: .sortedKeys), encoding: .utf8)!)
