import Foundation
import Testing
@testable import Clearance

@Suite struct RelocationTests {
    @Test func restoresPreviousCopyOnLaunchFailure() throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: home) }
        let incoming = home.appendingPathComponent("Downloads/Clearance.app")
        let installed = home.appendingPathComponent("Applications/Clearance.app")
        let plist = "Contents/Info.plist"
        func create(_ url: URL, _ version: String) throws {
            try manager.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": "local.clearance.menubar", "CFBundleShortVersionString": version]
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
        #expect(try manager.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path) == ["Clearance.app"])
    }

    @Test func detectsAppTranslocationPaths() {
        let translocated = URL(fileURLWithPath: "/private/var/folders/fv/abc/T/AppTranslocation/1234/d/Clearance.app")
        #expect(Relocation.isTranslocated(translocated))
        #expect(!Relocation.isTranslocated(URL(fileURLWithPath: "/Applications/Clearance.app")))
        #expect(!Relocation.isTranslocated(URL(fileURLWithPath: "/Users/example/Applications/Clearance.app")))
        #expect(!Relocation.isTranslocated(URL(fileURLWithPath: "/Users/example/Downloads/Clearance.app")))
    }
}
