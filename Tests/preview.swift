import AppKit

// Look for contrast in broad regions, so font rasterization and accent colors can vary.
func hasContent(_ image: NSBitmapImageRep, x: Range<Int>, y: Range<Int>, scale: Int) -> Bool {
    var low: CGFloat = 1
    var high: CGFloat = 0
    for row in y {
        for column in x {
            guard let color = image.colorAt(x: column * scale, y: row * scale)?.usingColorSpace(.sRGB),
                  color.alphaComponent > 0.5 else { continue }
            let brightness = 0.21 * color.redComponent + 0.72 * color.greenComponent + 0.07 * color.blueComponent
            low = min(low, brightness)
            high = max(high, brightness)
            if high - low > 0.16 { return true }
        }
    }
    return false
}

_ = NSApplication.shared
let screenHeight = Int(NSScreen.main?.visibleFrame.height ?? 800)
for name in ["panel", "states", "states-settings", "states-unconnected", "states-overflow", "states-setup"] {
    for theme in ["light", "dark"] {
        let path = "\(CommandLine.arguments[1])/\(name)-\(theme).png"
        func fail(_ reason: String) -> Never {
            print("\(path) failed preview check: \(reason)")
            exit(1)
        }
        guard let data = FileManager.default.contents(atPath: path), let image = NSBitmapImageRep(data: data)
        else { fail("missing or unreadable") }
        let width = image.pixelsWide
        let height = image.pixelsHigh
        if name == "states-setup" {
            guard width >= 200, height >= 200,
                  hasContent(image, x: width/4..<width*3/4, y: height/2..<height-10, scale: 1)
            else { fail("empty or truncated setup dialog") }
            continue
        }
        let scale = width / 358
        guard scale > 0, width == 358 * scale, height >= 300 * scale, height <= screenHeight * scale
        else { fail("unexpected menu size \(width)x\(height) for \(screenHeight)pt screen") }
        let bottom = height / scale
        guard let background = image.colorAt(x: 10 * scale, y: 22 * scale)?.usingColorSpace(.sRGB),
              (background.brightnessComponent > 0.5) == (theme == "light")
        else { fail("incorrect appearance") }
        for (label, x, y) in [
            ("title", 14..<90, 10..<38),
            ("remaining column", 210..<268, 52..<75),
            ("reset column", 300..<344, 52..<75),
            ("usage", 14..<160, 83..<bottom-45),
            ("settings", 14..<94, bottom-32..<bottom-8),
            ("quit", 305..<344, bottom-32..<bottom-8)
        ] {
            guard hasContent(image, x: x, y: y, scale: scale) else { fail("missing \(label)") }
        }
    }
}
print("Passed light and dark menu, settings, overflow and setup checks")
