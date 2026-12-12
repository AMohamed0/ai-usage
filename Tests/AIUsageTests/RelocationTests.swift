import Foundation
import Testing
@testable import AIUsage

@Suite struct RelocationTests {
    @Test func restoresPreviousCopyOnLaunchFailure() throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: home) }
        let incoming = home.appendingPathComponent("Downloads/AI Usage.app")
        let installed = home.appendingPathComponent("Applications/AI Usage.app")
        let plist = "Contents/Info.plist"
        func create(_ url: URL, _ version: String) throws {
            try manager.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": "local.ai-usage.menubar", "CFBundleShortVersionString": version]
            try PropertyListEncoder().encode(info).write(to: url.appendingPathComponent(plist))
        }
        try create(incoming, "1.10.0")
        try create(installed, "1.9.9")
        let previous = try Data(contentsOf: installed.appendingPathComponent(plist))
        var attempted = false
        do {
            _ = try Relocation.install(incoming, home: home) { destination in
                attempted = true
                #expect(try Data(contentsOf: destination.appendingPathComponent(plist)) != previous)
                throw Relocation.Failure.launch
            }
            Issue.record("Expected launch to fail")
        } catch Relocation.Failure.launch {}
        #expect(attempted)
        #expect(try Data(contentsOf: installed.appendingPathComponent(plist)) == previous)
        #expect(try manager.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path) == ["AI Usage.app"])
    }
}
