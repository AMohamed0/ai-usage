#if DEBUG
import AppKit
import SwiftUI
import UsageCore
import Providers

@MainActor
func renderPreview(at path: String) throws {
    _ = NSApplication.shared
    let model = Monitor(active: false)
    let base = URL(fileURLWithPath: "Tests/Fixtures")
    for (provider, name) in [(Provider.codex, "codex"), (.claude, "claude"), (.antigravity, "agy")] {
        let data = try Data(contentsOf: base.appendingPathComponent(name + ".json"))
        let rows: [UsageCore.Window]
        switch provider {
        case .codex: rows = try Quotas.codex(data)
        case .claude: rows = try Quotas.claude(data)
        case .antigravity: rows = try Quotas.google(data, at: model.now)
        }
        model.readings[provider] = Snapshot(at: model.now, rows: try rows.enumerated().map { index, row in
            try UsageCore.Window(group: row.group, label: row.label, percent: row.percent, count: row.count,
                                 reset: model.now.addingTimeInterval(index == 1 ? 300000 : 7280))
        })
    }
    for scheme in [ColorScheme.dark, .light] {
        let view = Panel(monitor: model).background(scheme == .light ? Color.white : Color(white: 0.15))
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw ReadError.unavailable }
        try png.write(to: URL(fileURLWithPath: path + (scheme == .light ? "-light.png" : "-dark.png")))
    }
}
#endif
