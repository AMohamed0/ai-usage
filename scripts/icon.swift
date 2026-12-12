import AppKit

// Draw the three allowance meters at each required resolution.
func chunk(_ key: String, _ bytes: Data) -> Data {
    let length = UInt32(bytes.count + 8).bigEndian
    return Data(key.utf8) + withUnsafeBytes(of: length) { Data($0) } + bytes
}

let sizes = [(16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"),
             (256, "ic08"), (512, "ic09"), (1024, "ic10")]
var images = Data()
for (pixels, key) in sizes {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Missing graphics context") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let factor = CGFloat(pixels) / 100
    context.cgContext.scaleBy(x: factor, y: factor)
    NSColor(srgbRed: 0.06, green: 0.14, blue: 0.24, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 86, height: 86), xRadius: 19, yRadius: 19).fill()
    for (index, length) in [54, 26, 40].enumerated() {
        for width in [54, length] {
            let color = width == length ? NSColor(srgbRed: 0.35, green: 0.91, blue: 0.85, alpha: 1)
                : NSColor.white.withAlphaComponent(0.2)
            color.setFill()
            let bar = NSRect(x: 23, y: 63 - index * 18, width: width, height: 10)
            NSBezierPath(roundedRect: bar, xRadius: 5, yRadius: 5).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Missing image") }
    images.append(chunk(key, png))
}
try chunk("icns", images).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
