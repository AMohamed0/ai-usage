import AppKit
import Darwin
import Providers

/// Puts a copy opened from anywhere else into `~/Applications`, where the CLIs can find it.
enum Relocation {
    private struct Occupied: Error {}
    private static let reopened = "--reopened"

    /// Copies `bundle` to `home/Applications`, replacing an older copy of this app.
    static func install(_ bundle: URL, home: URL) throws -> URL {
        let manager = FileManager.default
        let folder = home.appendingPathComponent("Applications")
        let destination = folder.appendingPathComponent("AI Usage.app")
        guard bundle.resolvingSymlinksInPath().path != destination.resolvingSymlinksInPath().path else {
            return destination
        }
        let existing = try? manager.attributesOfItem(atPath: destination.path)
        if let existing {
            // Never replace a link or another app that happens to share the name.
            guard existing[.type] as? FileAttributeType == .typeDirectory,
                  identifier(of: destination) == identifier(of: bundle) else { throw Occupied() }
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let stage = folder.appendingPathComponent(".ai-usage-" + UUID().uuidString)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }

        let copy = stage.appendingPathComponent("AI Usage.app")
        try manager.copyItem(at: bundle, to: copy)
        clearQuarantine(copy)
        let previous = stage.appendingPathComponent("previous.app")
        if existing != nil { try manager.moveItem(at: destination, to: previous) }
        do {
            try manager.moveItem(at: copy, to: destination)
        } catch {
            if existing != nil { try? manager.moveItem(at: previous, to: destination) }
            throw error
        }
        return destination
    }

    /// Moves a copy opened from outside an Applications folder, then reopens it from there.
    /// Returns when there is nothing to move or the move failed, so the app carries on where it is.
    @MainActor static func relaunchFromApplications() {
        let bundle = Bundle.main.bundleURL
        // A copy that was just reopened never moves again, whatever it concludes about its location.
        guard bundle.pathExtension == "app", !CommandLine.arguments.contains(reopened),
              !Integrations.current.canConnect,
              let destination = try? install(bundle, home: Integrations.home) else { return }
        // An older copy may still be running, and one menu bar item is enough.
        if let identifier = Bundle.main.bundleIdentifier {
            for other in NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            where other != .current {
                other.terminate()
            }
        }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-n", destination.path, "--args", reopened]
        guard (try? open.run()) != nil else { return }
        open.waitUntilExit()
        if open.terminationStatus == 0 { exit(0) }
    }

    private static func identifier(of bundle: URL) -> String? {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleIdentifier"] as? String
    }

    /// The person already allowed this download to run. Without this, macOS asks again for the copy.
    private static func clearQuarantine(_ bundle: URL) {
        let paths = [bundle.path] + (FileManager.default.enumerator(atPath: bundle.path)?
            .compactMap { ($0 as? String).map { bundle.path + "/" + $0 } } ?? [])
        for path in paths { removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }
}
