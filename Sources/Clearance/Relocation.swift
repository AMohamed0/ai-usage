import AppKit
import Providers

/// Places a downloaded copy in ~/Applications so the CLIs have a stable path.
enum Relocation {
    enum Failure: LocalizedError {
        case occupied, newer, launch, translocated
        var errorDescription: String? {
            switch self {
            case .occupied: return "Check the existing Clearance app in ~/Applications. It was left untouched."
            case .newer: return "A newer Clearance is already installed. Open it from ~/Applications."
            case .launch: return "Couldn’t open the new copy of Clearance in ~/Applications."
            case .translocated: return "Move Clearance.app to Applications in Finder, then open it there to connect the CLIs."
            }
        }
    }

    private static let reopened = "--reopened"

    static func isTranslocated(_ bundle: URL) -> Bool {
        bundle.standardizedFileURL.path.contains("/AppTranslocation/")
    }

    private static func version(of bundle: URL) throws -> [Int] {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "local.clearance.menubar",
              let version = info["CFBundleShortVersionString"] as? String else { throw Failure.occupied }
        let parts = version.components(separatedBy: ".")
        let numbers = parts.compactMap(Int.init)
        guard parts.count == 3, numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }) else { throw Failure.occupied }
        return numbers
    }

    /// Retain the previous bundle until the new copy has been accepted by Launch Services.
    static func install(_ bundle: URL, home: URL, launch: (URL) throws -> Void = { _ in }) throws -> URL {
        let manager = FileManager.default
        let folder = home.appendingPathComponent("Applications")
        let destination = folder.appendingPathComponent("Clearance.app")
        let incoming = try version(of: bundle)
        if bundle.standardizedFileURL.path == destination.standardizedFileURL.path { return destination }
        let existing = try? manager.attributesOfItem(atPath: destination.path)
        if let existing {
            guard existing[.type] as? FileAttributeType == .typeDirectory else { throw Failure.occupied }
            if incoming.lexicographicallyPrecedes(try version(of: destination)) { throw Failure.newer }
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let stage = folder.appendingPathComponent(".clearance-" + UUID().uuidString)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        let previous = stage.appendingPathComponent("previous.app")
        let copy = stage.appendingPathComponent("Clearance.app")
        // Keep the backup if even restoring it fails.
        defer {
            if !manager.fileExists(atPath: previous.path) { try? manager.removeItem(at: stage) }
        }
        try manager.copyItem(at: bundle, to: copy)
        if existing != nil { try manager.moveItem(at: destination, to: previous) }
        do {
            try manager.moveItem(at: copy, to: destination)
            do {
                try launch(destination)
            } catch {
                try manager.moveItem(at: destination, to: copy)
                throw error
            }
        } catch {
            if existing != nil { try manager.moveItem(at: previous, to: destination) }
            throw error
        }
        if existing != nil { try? manager.removeItem(at: previous) }
        return destination
    }

    @MainActor static func relaunchFromApplications(allowReopened: Bool = false) throws {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension == "app", !Integrations.current.canConnect else { return }
        if isTranslocated(bundle) { throw Failure.translocated }
        guard allowReopened || !CommandLine.arguments.contains(reopened) else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "local.clearance.menubar")
        let destination = try install(bundle, home: Integrations.home) { url in
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", url.path, "--args", reopened]
            try open.run()
            open.waitUntilExit()
            guard open.terminationStatus == 0 else { throw Failure.launch }
        }
        for other in running where other != .current && other.bundleURL?.path == destination.path {
            other.terminate()
        }
        exit(0)
    }
}
