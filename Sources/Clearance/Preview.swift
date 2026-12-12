#if DEBUG
import AppKit
import SwiftUI
import UsageCore
import Providers

@MainActor
func renderPreview(at path: String) throws {
    _ = NSApplication.shared
    let model = Monitor(active: false, liveUpdates: true)
    let base = URL(fileURLWithPath: "Tests/Fixtures")
    for (provider, name) in [(Provider.codex, "codex"), (.claude, "claude"), (.antigravity, "agy-statusline")] {
        let data = try Data(contentsOf: base.appendingPathComponent(name + ".json"))
        let rows: [UsageCore.Window]
        switch provider {
        case .codex: rows = try Quotas.codex(data)
        case .claude: rows = try Quotas.claude(data)
        case .antigravity: rows = try Quotas.googleStatusLine(data, at: model.now).rows
        }
        model.readings[provider] = Snapshot(at: model.now, rows: try rows.enumerated().map { index, row in
            let reset = row.reset == nil ? nil : model.now.addingTimeInterval(index % 2 == 1 ? 300000 : 7280)
            return try UsageCore.Window(group: row.group, label: row.label, percent: row.percent,
                                        count: row.count, reset: reset)
        })
    }
    try writeSchemes(model: model, path: path)
}

@MainActor
func renderStatePreview(at path: String) throws {
    _ = NSApplication.shared
    let model = Monitor(active: false, liveUpdates: true)
    let now = model.now
    model.busy = [.codex]
    model.readings[.codex] = Snapshot(at: now.addingTimeInterval(-180), rows: [
        try UsageCore.Window(label: "5 hours", percent: 0, reset: now.addingTimeInterval(4200)),
        try UsageCore.Window(label: "Weekly", percent: 18, reset: nil)
    ])
    model.readings[.claude] = Snapshot(at: now.addingTimeInterval(-900), rows: [
        try UsageCore.Window(label: "5 hours", percent: 50, reset: now.addingTimeInterval(-60)),
        try UsageCore.Window(label: "Weekly", percent: 42, reset: now.addingTimeInterval(250000))
    ])
    model.readings[.antigravity] = Snapshot(at: now.addingTimeInterval(-240), rows: [
        try UsageCore.Window(group: "Gemini Models", label: "5 hours", percent: 76,
                             reset: now.addingTimeInterval(5400)),
        try UsageCore.Window(group: "Claude & GPT via Google", label: "5 hours", percent: 100,
                             reset: nil, updatedAt: now.addingTimeInterval(-1500))
    ])
    model.failures[.antigravity] = "Request timed out. Try refreshing."
    try writeSchemes(model: model, path: path)
    model.canConnect = true
    try writeSchemes(model: model, path: path + "-settings", settings: true)
    model.canConnect = false
    try writeSchemes(model: model, path: path + "-unconnected", settings: true)
    try writeSetup(path: path + "-setup")
    model.canConnect = true
    model.readings[.codex] = Snapshot(at: now, rows: try (1...30).map {
        try UsageCore.Window(group: "Group \($0)", label: "Daily", percent: 75)
    })
    try writeSchemes(model: model, path: path + "-overflow", settings: true)
}

@MainActor
private func writeSchemes(model: Monitor, path: String, settings: Bool = false) throws {
    for scheme in [ColorScheme.dark, .light] {
        // Rounded like the menu itself, with an edge that shows on any page background.
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let view = Panel(monitor: model, settings: settings).background(scheme == .light ? Color.white : Color(white: 0.15))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(white: 0.5, opacity: 0.4)))
            .environment(\.colorScheme, scheme)
        // Native controls need a hosting window to draw correctly.
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try write(host, to: path + (scheme == .light ? "-light.png" : "-dark.png"))
    }
}

/// The first-launch question as the system lays it out, without showing it on screen.
@MainActor
private func writeSetup(path: String) throws {
    // AppKit resolves some alert colors at creation and others while drawing.
    let previous = NSApp.appearance
    defer { NSApp.appearance = previous }
    for (appearance, name) in [(NSAppearance.Name.darkAqua, "-dark.png"), (.aqua, "-light.png")] {
        NSApp.appearance = NSAppearance(named: appearance)
        // The question a copy opened from Applications asks, as the install steps describe.
        let alert = Setup.alert(moving: false)
        // The bundle supplies the icon in the app. A bare executable has none.
        alert.icon = NSImage(contentsOfFile: "docs/icon.png")
        alert.window.appearance = NSApp.appearance
        alert.layout()
        guard let view = alert.window.contentView else {
            throw ReadError.unavailable
        }
        view.layoutSubtreeIfNeeded()
        // Capture the real controls over a solid backdrop. The window frame's
        // glass material renders white offscreen on macOS 26, even in dark mode.
        try write(view, to: path + name, background: .windowBackgroundColor)
    }
}

@MainActor
private func write(_ view: NSView, to path: String, background: NSColor? = nil) throws {
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw ReadError.unavailable }
    if let background {
        guard let context = NSGraphicsContext(bitmapImageRep: image) else { throw ReadError.unavailable }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            let shape = NSBezierPath(roundedRect: view.bounds, xRadius: 16, yRadius: 16)
            shape.addClip()
            background.setFill()
            shape.fill()
            view.displayIgnoringOpacity(view.bounds, in: context)
        }
    } else {
        view.cacheDisplay(in: view.bounds, to: image)
    }
    guard let png = image.representation(using: .png, properties: [:]) else { throw ReadError.unavailable }
    try png.write(to: URL(fileURLWithPath: path))
}
#endif
