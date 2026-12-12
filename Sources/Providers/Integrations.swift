import Darwin
import Foundation

/// Adds and removes the commands that let the CLIs report to this app, and leaves everything
/// else in their settings as it was.
public struct Integrations: Sendable {
    /// Where the app may live for the CLIs to find it.
    public enum Location: CaseIterable, Sendable {
        case user, system

        /// The executable as a shell sees it. `$HOME` keeps settings that are shared between Macs valid.
        var executable: String {
            (self == .user ? "$HOME" : "") + "/Applications/Clearance.app/Contents/MacOS/Clearance"
        }
    }

    /// Previous app bundle locations cleaned up automatically when connecting or disconnecting.
    private static let legacyExecutables = [
        "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage",
        "/Applications/AI Usage.app/Contents/MacOS/AIUsage"
    ]

    private static var allExecutables: [String] {
        Location.allCases.map(\.executable) + legacyExecutables
    }

    public struct Report: Sendable {
        public private(set) var messages: [String] = []
        public private(set) var errors: [String] = []
        public private(set) var changed = false
        public var failed: Bool { !errors.isEmpty }
        public private(set) var hasConnectedCLI = false

        fileprivate mutating func record(_ result: Outcome, connecting: Bool = false) {
            switch result {
            case .unchanged: hasConnectedCLI = connecting
            case .updated(let message):
                changed = true
                hasConnectedCLI = connecting
                messages.append(message)
            case .skipped(let message): messages.append(message)
            case .failed(let message):
                errors.append(message)
                messages.append(message)
            }
        }
    }

    fileprivate enum Outcome {
        case unchanged, updated(String), skipped(String), failed(String)
    }

    private struct Failure: Error {
        let message: String
    }

    private struct File {
        let label: String
        let url: URL
        let text: String
        let root: JSONNode
    }

    private enum Opened {
        case file(File), absent, skipped(String)
    }

    private let home: URL
    private let location: Location?
    private var writes = true

    public init(home: URL, bundle: URL) {
        self.home = home
        let path = bundle.resolvingSymlinksInPath().path
        let user = home.appendingPathComponent("Applications/Clearance.app").resolvingSymlinksInPath().path
        location = path == user ? .user : path == "/Applications/Clearance.app" ? .system : nil
    }

    /// The CLIs can only call an app that stays in an Applications folder.
    public var canConnect: Bool { location != nil }

    public func connect() -> Report {
        guard let location else {
            var report = Report()
            report.record(.failed("Move Clearance to an Applications folder to connect the CLIs."))
            return report
        }
        return run(location)
    }

    public func disconnect() -> Report { run(nil) }

    /// A source install can already be connected. Missing or skipped settings alone prove nothing.
    public var alreadyConnected: Bool {
        var rehearsal = self
        rehearsal.writes = false
        let report = rehearsal.connect()
        return report.hasConnectedCLI && !report.changed && !report.failed
    }

    private func run(_ target: Location?) -> Report {
        var report = Report()
        for step in [claude, codex, antigravity] {
            do {
                report.record(try step(target), connecting: target != nil)
            } catch {
                report.record(.failed((error as? Failure)?.message ?? "Couldn’t update the CLI settings."))
            }
        }
        return report
    }

    // MARK: Commands

    static func claudeHook(_ executable: String) -> String {
        "if [ -x \"\(executable)\" ]; then printf '%s' \"$input\" | \"\(executable)\" "
            + "--capture-claude >/dev/null 2>&1 || true; fi; "
    }

    static func codexCommand(_ executable: String) -> String {
        "if [ -x \"\(executable)\" ]; then \"\(executable)\" --notify-codex "
            + ">/dev/null 2>&1 || true; fi; printf '{}\\n'"
    }

    static func antigravityCommand(_ executable: String) -> String {
        "if [ -x \"\(executable)\" ]; then \"\(executable)\" --capture-agy >/dev/null 2>&1 || true; fi"
    }

    /// A status line of its own, for people who have none. It prints nothing, so none is shown.
    static func claudeCommand(_ executable: String) -> String {
        "if [ -x \"\(executable)\" ]; then \"\(executable)\" --capture-claude >/dev/null 2>&1 || true; "
            + "else cat >/dev/null; fi"
    }

    private static let claudePrefix = "input=$(cat); "

    /// What goes around a status line command that does not keep its input in `$input` itself.
    /// The command stays whole between the two parts, so removing them restores it exactly.
    static func claudeWrapper(_ executable: String, legacy: Bool = false) -> (start: String, end: String) {
        // A sentinel keeps command substitution from stripping trailing newlines from JSON.
        let read = legacy ? claudePrefix : "input=$(cat; printf .); input=${input%.}; "
        return (read + claudeHook(executable) + "printf '%s' \"$input\" | {\n", "\n}")
    }

    // MARK: Claude Code

    /// Captures the status line input. An existing command keeps its input and its output, and
    /// only that string changes in the file.
    private func claude(_ location: Location?) throws -> Outcome {
        let updated = "Updated Claude status line."
        let unrecognized = "Unrecognized Claude status line. Left it unchanged."
        let path = ".claude/settings.json"
        func statusLine(_ command: String) -> JSONNode {
            .object([("type", .string("command")), ("command", .string(command))])
        }

        let file: File
        switch open(path, label: "Claude settings") {
        case .skipped(let message): return .failed(message)
        case .absent:
            guard let location else { return .unchanged }
            guard isDirectory(".claude") else {
                return .skipped("Claude config directory absent. Skipped status line integration.")
            }
            let line = statusLine(Self.claudeCommand(location.executable))
            try create(.object([("statusLine", line)]), at: path, label: "Claude settings")
            return .updated(updated)
        case .file(let opened): file = opened
        }

        let ending = file.text.hasSuffix("\n") ? "\n" : ""
        let own = Set(Self.allExecutables.map { Self.claudeCommand($0) })
        guard let line = file.root["statusLine"] else {
            guard let location else { return .unchanged }
            let added = file.root.setting("statusLine", to: statusLine(Self.claudeCommand(location.executable)))
            try write(added.text() + ending, to: file)
            return .updated(updated)
        }
        guard line.members != nil, line["type"]?.string == "command", let command = line["command"],
              let old = command.string else { return location == nil ? .unchanged : .skipped(unrecognized) }
        let hooks = Self.allExecutables.map { Self.claudeHook($0) }

        let wrappers = Self.allExecutables.flatMap {
            [Self.claudeWrapper($0), Self.claudeWrapper($0, legacy: true)]
        }
        let wrapper = wrappers.first { old.hasPrefix($0.start) && old.hasSuffix($0.end) }
        var new = old
        if let location {
            let current = Self.claudeHook(location.executable)
            if own.contains(old) {
                // A status line this app added, possibly from the other Applications folder.
                new = Self.claudeCommand(location.executable)
            } else if let wrapper {
                let original = old.dropFirst(wrapper.start.count).dropLast(wrapper.end.count)
                let replacement = Self.claudeWrapper(location.executable)
                new = replacement.start + original + replacement.end
            } else if old.contains(current) {
                return .unchanged
            } else if let moved = hooks.first(where: old.contains) {
                new = old.replacingFirst(moved, with: current)
            } else if old.hasPrefix(Self.claudePrefix) {
                new = Self.claudePrefix + current + old.dropFirst(Self.claudePrefix.count)
            } else {
                let wrapper = Self.claudeWrapper(location.executable)
                new = wrapper.start + old + wrapper.end
                guard Self.parses(old), Self.parses(new) else {
                    return .skipped("Claude status line is not a shell command this app can extend. Left it unchanged.")
                }
            }
            if new == old { return .unchanged }
        } else if own.contains(old) {
            try write(file.root.setting("statusLine", to: nil).text() + ending, to: file)
            return .updated(updated)
        } else {
            if let wrapper {
                new = String(old.dropFirst(wrapper.start.count).dropLast(wrapper.end.count))
            } else {
                for hook in hooks { new = new.replacingFirst(hook, with: "") }
            }
            if new == old { return .unchanged }
        }

        guard case .scalar(_, let range?) = command else { return .skipped(unrecognized) }
        var bytes = Array(file.text.utf8)
        bytes.replaceSubrange(range, with: Array(JSONNode.encode(new).utf8))
        let result = String(decoding: bytes, as: UTF8.self)
        guard let expected = Self.object(file.text), let written = Self.object(result),
              let expectedLine = expected["statusLine"] as? NSMutableDictionary else {
            throw Failure(message: "Unexpected Claude settings change.")
        }
        expectedLine["command"] = new
        guard expected.isEqual(written) else { throw Failure(message: "Unexpected Claude settings change.") }
        try write(result, to: file)
        return .updated(updated)
    }

    /// Whether `/bin/sh` accepts the command, without running it.
    private static func parses(_ command: String) -> Bool {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-n", "-c", command]
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        guard (try? shell.run()) != nil else { return false }
        shell.waitUntilExit()
        return shell.terminationStatus == 0
    }

    private static func object(_ text: String) -> NSMutableDictionary? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .mutableContainers) as? NSMutableDictionary
    }

    // MARK: Codex

    private func codex(_ location: Location?) throws -> Outcome {
        let ours = Set(Self.allExecutables.map { Self.codexCommand($0) })
        func entry(_ command: String) -> JSONNode {
            .object([("hooks", .array([.object([("type", .string("command")), ("command", .string(command))])]))])
        }
        func isOurs(_ item: JSONNode) -> Bool {
            item["command"]?.string.map(ours.contains) ?? false
        }

        let file: File
        switch open(".codex/hooks.json", label: "Codex hooks") {
        case .skipped(let message): return .failed(message)
        case .absent:
            guard let location else { return .unchanged }
            guard isDirectory(".codex") else { return .skipped("Codex config directory absent. Skipped Stop hook integration.") }
            let root = JSONNode.object([("hooks", .object([("Stop", .array([entry(Self.codexCommand(location.executable))]))]))])
            try create(root, at: ".codex/hooks.json", label: "Codex hooks")
            return .updated("Updated Codex Stop hook.")
        case .file(let opened): file = opened
        }

        var root = file.root
        let hooks = root["hooks"]
        if let location {
            let current = Self.codexCommand(location.executable)
            guard hooks == nil || hooks?.members != nil else { return .skipped("Unexpected Codex hooks format. Left it unchanged.") }
            let stop = hooks?["Stop"]
            guard stop == nil || stop?.items != nil else {
                return .skipped("Unexpected Codex Stop hooks format. Left it unchanged.")
            }
            // A hook left by a copy of the app in the other Applications folder is pointed here.
            var found = false, changed = false
            var entries = (stop?.items ?? []).map { entry -> JSONNode in
                guard let items = entry["hooks"]?.items, items.contains(where: isOurs) else { return entry }
                found = true
                return entry.setting("hooks", to: .array(items.map { item in
                    guard isOurs(item), item["command"]?.string != current else { return item }
                    changed = true
                    return item.setting("command", to: .string(current))
                }))
            }
            if !found {
                entries.append(entry(current))
                changed = true
            }
            guard changed else { return .unchanged }
            root = root.setting("hooks", to: (hooks ?? .object([])).setting("Stop", to: .array(entries)))
        } else {
            guard let hooks, hooks.members != nil, let stop = hooks["Stop"]?.items else { return .unchanged }
            var changed = false
            var kept: [JSONNode] = []
            for entry in stop {
                guard let members = entry.members, let items = entry["hooks"]?.items else {
                    kept.append(entry)
                    continue
                }
                let rest = items.filter { !isOurs($0) }
                if rest.count == items.count {
                    kept.append(entry)
                    continue
                }
                changed = true
                if !rest.isEmpty || members.contains(where: { $0.key != "hooks" }) {
                    kept.append(entry.setting("hooks", to: .array(rest)))
                }
            }
            guard changed else { return .unchanged }
            let remaining = hooks.setting("Stop", to: kept.isEmpty ? nil : .array(kept))
            root = root.setting("hooks", to: remaining.members?.isEmpty == true ? nil : remaining)
        }
        try write(root.text() + "\n", to: file)
        return .updated("Updated Codex Stop hook.")
    }

    // MARK: Antigravity

    private func antigravity(_ location: Location?) throws -> Outcome {
        let ours = Set(Self.allExecutables.map { Self.antigravityCommand($0) })
        func statusLine(_ command: String) -> JSONNode {
            .object([("type", .string("command")), ("command", .string(command)),
                     ("stack_with_default", .scalar("true", at: nil))])
        }
        let path = ".gemini/antigravity-cli/settings.json"

        let file: File
        switch open(path, label: "Antigravity settings") {
        case .skipped(let message): return .failed(message)
        case .absent:
            guard let location else { return .unchanged }
            guard isDirectory(".gemini/antigravity-cli") else {
                return .skipped("Antigravity config directory absent. Skipped status line integration.")
            }
            let line = statusLine(Self.antigravityCommand(location.executable))
            try create(.object([("statusLine", line)]), at: path, label: "Antigravity settings")
            return .updated("Updated Antigravity status line.")
        case .file(let opened): file = opened
        }

        var root = file.root
        let line = root["statusLine"]
        let installed = line?["command"]?.string.map(ours.contains) ?? false
        if let location {
            let current = Self.antigravityCommand(location.executable)
            if let line, installed {
                if line["command"]?.string == current { return .unchanged }
                root = root.setting("statusLine", to: line.setting("command", to: .string(current)))
            } else if line != nil {
                return .skipped("Existing Antigravity status line left unchanged.")
            } else {
                root = root.setting("statusLine", to: statusLine(current))
            }
        } else {
            guard installed else { return .unchanged }
            root = root.setting("statusLine", to: nil)
        }
        try write(root.text() + "\n", to: file)
        return .updated("Updated Antigravity status line.")
    }

    // MARK: Files

    /// Follows a symlink to the real settings file, so a file kept in a dotfiles folder stays there.
    private func open(_ path: String, label: String) -> Opened {
        let link = home.appendingPathComponent(path)
        let manager = FileManager.default
        let isLink = (try? manager.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType) == .typeSymbolicLink
        guard manager.fileExists(atPath: link.path) else {
            return isLink ? .skipped("\(label) symlink target is missing. Left it unchanged.") : .absent
        }
        let url = link.resolvingSymlinksInPath()
        guard let text = try? String(contentsOf: url, encoding: .utf8), let root = try? JSONNode(parsing: text) else {
            return .skipped("Invalid \(label) JSON. Left it unchanged.")
        }
        guard root.members != nil else { return .skipped("Unexpected \(label) format. Left it unchanged.") }
        return .file(File(label: label, url: url, text: text, root: root))
    }

    private func isDirectory(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: home.appendingPathComponent(path).path, isDirectory: &directory)
            && directory.boolValue
    }

    /// Replaces the file in one step, with its permissions, unless something else changed it meanwhile.
    private func write(_ text: String, to file: File) throws {
        guard writes else { return }
        let manager = FileManager.default
        let mode = (try? manager.attributesOfItem(atPath: file.url.path)[.posixPermissions]) ?? 0o600
        let temporary = try stage(text, beside: file.url, mode: mode, label: file.label)
        defer { try? manager.removeItem(at: temporary) }
        guard (try? String(contentsOf: file.url, encoding: .utf8)) == file.text else {
            throw Failure(message: "\(file.label) changed during setup. Try again.")
        }
        guard rename(temporary.path, file.url.path) == 0 else {
            throw Failure(message: "Couldn’t write \(file.label).")
        }
    }

    private func create(_ root: JSONNode, at path: String, label: String) throws {
        guard writes else { return }
        let url = home.appendingPathComponent(path)
        let manager = FileManager.default
        let temporary = try stage(root.text() + "\n", beside: url, mode: 0o600, label: label)
        defer { try? manager.removeItem(at: temporary) }
        guard (try? manager.attributesOfItem(atPath: url.path)) == nil else {
            throw Failure(message: "\(label) changed during setup. Try again.")
        }
        guard rename(temporary.path, url.path) == 0 else { throw Failure(message: "Couldn’t write \(label).") }
    }

    private func stage(_ text: String, beside url: URL, mode: Any, label: String) throws -> URL {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".clearance-" + UUID().uuidString)
        let manager = FileManager.default
        guard manager.createFile(atPath: temporary.path, contents: Data(text.utf8),
                                 attributes: [.posixPermissions: 0o600]) else {
            throw Failure(message: "Couldn’t write \(label).")
        }
        do {
            try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: temporary.path)
        } catch {
            try? manager.removeItem(at: temporary)
            throw Failure(message: "Couldn’t write \(label).")
        }
        return temporary
    }
}

private extension String {
    func replacingFirst(_ target: String, with replacement: String) -> String {
        guard let range = range(of: target) else { return self }
        return replacingCharacters(in: range, with: replacement)
    }
}
