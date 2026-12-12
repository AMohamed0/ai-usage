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
            (self == .user ? "$HOME" : "") + "/Applications/AI Usage.app/Contents/MacOS/AIUsage"
        }
    }

    public struct Report {
        public var messages: [String] = []
        public var failed = false
        /// Whether any settings file was, or in a rehearsal would be, written.
        public var changed = false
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
        let user = home.appendingPathComponent("Applications/AI Usage.app").resolvingSymlinksInPath().path
        location = path == user ? .user : path == "/Applications/AI Usage.app" ? .system : nil
    }

    /// The CLIs can only call an app that stays in an Applications folder.
    public var canConnect: Bool { location != nil }

    public func connect() -> Report {
        guard let location else {
            return Report(messages: ["Move AI Usage to an Applications folder to connect the CLIs."], failed: true)
        }
        return run { try [claude(location), codex(location), antigravity(location)] }
    }

    public func disconnect() -> Report {
        run { try [claude(nil), codex(nil), antigravity(nil)] }
    }

    /// Whether connecting would still change a settings file. Nothing is written to find out.
    public var pending: Bool {
        var rehearsal = self
        rehearsal.writes = false
        return rehearsal.connect().changed
    }

    private func run(_ steps: () throws -> [String?]) -> Report {
        do {
            let messages = try steps().compactMap { $0 }
            return Report(messages: messages, changed: messages.contains { $0.hasPrefix("Updated ") })
        } catch {
            return Report(messages: [(error as? Failure)?.message ?? "Couldn’t update the CLI settings."],
                          failed: true)
        }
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
    static func claudeWrapper(_ executable: String) -> (start: String, end: String) {
        (claudePrefix + claudeHook(executable) + "printf '%s' \"$input\" | {\n", "\n}")
    }

    // MARK: Claude Code

    /// Captures the status line input. An existing command keeps its input and its output, and
    /// only that string changes in the file.
    private func claude(_ location: Location?) throws -> String? {
        let updated = "Updated Claude status line."
        let unrecognized = "Unrecognized Claude status line. Left it unchanged."
        let path = ".claude/settings.json"
        func statusLine(_ command: String) -> JSONNode {
            .object([("type", .string("command")), ("command", .string(command))])
        }

        let file: File
        switch open(path, label: "Claude settings") {
        case .skipped(let message): return message
        case .absent:
            guard let location else { return nil }
            guard isDirectory(".claude") else {
                return "Claude config directory absent. Skipped status line integration."
            }
            let line = statusLine(Self.claudeCommand(location.executable))
            try create(.object([("statusLine", line)]), at: path, label: "Claude settings")
            return updated
        case .file(let opened): file = opened
        }

        let ending = file.text.hasSuffix("\n") ? "\n" : ""
        let own = Set(Location.allCases.map { Self.claudeCommand($0.executable) })
        guard let line = file.root["statusLine"] else {
            guard let location else { return nil }
            let added = file.root.setting("statusLine", to: statusLine(Self.claudeCommand(location.executable)))
            try write(added.text() + ending, to: file)
            return updated
        }
        guard line.members != nil, line["type"]?.string == "command", let command = line["command"],
              let old = command.string else { return location == nil ? nil : unrecognized }
        let hooks = Location.allCases.map { Self.claudeHook($0.executable) }

        var new = old
        if let location {
            let current = Self.claudeHook(location.executable)
            if own.contains(old) {
                // A status line this app added, possibly from the other Applications folder.
                new = Self.claudeCommand(location.executable)
            } else if old.contains(current) {
                return nil
            } else if let moved = hooks.first(where: old.contains) {
                new = old.replacingFirst(moved, with: current)
            } else if old.hasPrefix(Self.claudePrefix) {
                new = Self.claudePrefix + current + old.dropFirst(Self.claudePrefix.count)
            } else {
                let wrapper = Self.claudeWrapper(location.executable)
                new = wrapper.start + old + wrapper.end
                guard Self.parses(old), Self.parses(new) else {
                    return "Claude status line is not a shell command this app can extend. Left it unchanged."
                }
            }
            if new == old { return nil }
        } else if own.contains(old) {
            try write(file.root.setting("statusLine", to: nil).text() + ending, to: file)
            return updated
        } else {
            let wrappers = Location.allCases.map { Self.claudeWrapper($0.executable) }
            if let wrapper = wrappers.first(where: { old.hasPrefix($0.start) && old.hasSuffix($0.end) }) {
                new = String(old.dropFirst(wrapper.start.count).dropLast(wrapper.end.count))
            } else {
                for hook in hooks { new = new.replacingFirst(hook, with: "") }
            }
            if new == old { return nil }
        }

        guard case .scalar(_, let range?) = command else { return unrecognized }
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
        return updated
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

    private func codex(_ location: Location?) throws -> String? {
        let ours = Set(Location.allCases.map { Self.codexCommand($0.executable) })
        func entry(_ command: String) -> JSONNode {
            .object([("hooks", .array([.object([("type", .string("command")), ("command", .string(command))])]))])
        }
        func isOurs(_ item: JSONNode) -> Bool {
            item["command"]?.string.map(ours.contains) ?? false
        }

        let file: File
        switch open(".codex/hooks.json", label: "Codex hooks") {
        case .skipped(let message): return message
        case .absent:
            guard let location else { return nil }
            guard isDirectory(".codex") else { return "Codex config directory absent. Skipped Stop hook integration." }
            let root = JSONNode.object([("hooks", .object([("Stop", .array([entry(Self.codexCommand(location.executable))]))]))])
            try create(root, at: ".codex/hooks.json", label: "Codex hooks")
            return "Updated Codex Stop hook."
        case .file(let opened): file = opened
        }

        var root = file.root
        let hooks = root["hooks"]
        if let location {
            let current = Self.codexCommand(location.executable)
            guard hooks == nil || hooks?.members != nil else { return "Unexpected Codex hooks format. Left it unchanged." }
            let stop = hooks?["Stop"]
            guard stop == nil || stop?.items != nil else {
                return "Unexpected Codex Stop hooks format. Left it unchanged."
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
            guard changed else { return nil }
            root = root.setting("hooks", to: (hooks ?? .object([])).setting("Stop", to: .array(entries)))
        } else {
            guard let hooks, hooks.members != nil, let stop = hooks["Stop"]?.items else { return nil }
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
            guard changed else { return nil }
            let remaining = hooks.setting("Stop", to: kept.isEmpty ? nil : .array(kept))
            root = root.setting("hooks", to: remaining.members?.isEmpty == true ? nil : remaining)
        }
        try write(root.text() + "\n", to: file)
        return "Updated Codex Stop hook."
    }

    // MARK: Antigravity

    private func antigravity(_ location: Location?) throws -> String? {
        let ours = Set(Location.allCases.map { Self.antigravityCommand($0.executable) })
        func statusLine(_ command: String) -> JSONNode {
            .object([("type", .string("command")), ("command", .string(command)),
                     ("stack_with_default", .scalar("true", at: nil))])
        }
        let path = ".gemini/antigravity-cli/settings.json"

        let file: File
        switch open(path, label: "Antigravity settings") {
        case .skipped(let message): return message
        case .absent:
            guard let location else { return nil }
            guard isDirectory(".gemini/antigravity-cli") else {
                return "Antigravity config directory absent. Skipped status line integration."
            }
            let line = statusLine(Self.antigravityCommand(location.executable))
            try create(.object([("statusLine", line)]), at: path, label: "Antigravity settings")
            return "Updated Antigravity status line."
        case .file(let opened): file = opened
        }

        var root = file.root
        let line = root["statusLine"]
        let installed = line?["command"]?.string.map(ours.contains) ?? false
        if let location {
            let current = Self.antigravityCommand(location.executable)
            if let line, installed {
                if line["command"]?.string == current { return nil }
                root = root.setting("statusLine", to: line.setting("command", to: .string(current)))
            } else if line != nil {
                return "Existing Antigravity status line left unchanged."
            } else {
                root = root.setting("statusLine", to: statusLine(current))
            }
        } else {
            guard installed else { return nil }
            root = root.setting("statusLine", to: nil)
        }
        try write(root.text() + "\n", to: file)
        return "Updated Antigravity status line."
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
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".ai-usage-" + UUID().uuidString)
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

/// A JSON document that keeps the order of its keys and the exact text of every string and
/// number, so rewriting a settings file changes only what was meant to change.
indirect enum JSONNode {
    /// The source text of a string, number, `true`, `false` or `null`, and where it was read from.
    case scalar(String, at: Range<Int>?)
    case array([JSONNode])
    case object([(key: String, value: JSONNode)])

    struct Invalid: Error {}

    init(parsing text: String) throws {
        let bytes = Array(text.utf8)
        // Foundation decides what is valid JSON. The parser below only has to find the structure.
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) != nil else { throw Invalid() }
        var parser = Parser(bytes: bytes)
        self = try parser.value()
        parser.skipSpace()
        guard parser.index == bytes.count else { throw Invalid() }
    }

    static func string(_ value: String) -> JSONNode { .scalar(encode(value), at: nil) }

    var string: String? {
        guard case .scalar(let raw, _) = self, raw.hasPrefix("\"") else { return nil }
        return Self.decode(raw)
    }

    var members: [(key: String, value: JSONNode)]? {
        if case .object(let members) = self { return members }
        return nil
    }

    var items: [JSONNode]? {
        if case .array(let items) = self { return items }
        return nil
    }

    /// The value for a key, treating `null` as absent.
    subscript(key: String) -> JSONNode? {
        guard let value = members?.first(where: { $0.key == key })?.value else { return nil }
        if case .scalar("null", _) = value { return nil }
        return value
    }

    /// Replaces the value where the key already is, adds it at the end, or removes it for `nil`.
    func setting(_ key: String, to value: JSONNode?) -> JSONNode {
        guard var members else { return self }
        let index = members.firstIndex { $0.key == key }
        switch (index, value) {
        case (let index?, let value?): members[index].value = value
        case (let index?, nil): members.remove(at: index)
        case (nil, let value?): members.append((key, value))
        case (nil, nil): break
        }
        return .object(members)
    }

    func text(depth: Int = 0) -> String {
        let inner = String(repeating: "  ", count: depth + 1), outer = String(repeating: "  ", count: depth)
        switch self {
        case .scalar(let raw, _):
            return raw
        case .array(let items):
            if items.isEmpty { return "[]" }
            return "[\n" + items.map { inner + $0.text(depth: depth + 1) }.joined(separator: ",\n") + "\n" + outer + "]"
        case .object(let members):
            if members.isEmpty { return "{}" }
            return "{\n" + members.map { inner + Self.encode($0.key) + ": " + $0.value.text(depth: depth + 1) }
                .joined(separator: ",\n") + "\n" + outer + "}"
        }
    }

    static func encode(_ value: String) -> String {
        var text = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": text += "\\\""
            case "\\": text += "\\\\"
            case "\n": text += "\\n"
            case "\r": text += "\\r"
            case "\t": text += "\\t"
            case "\u{08}": text += "\\b"
            case "\u{0C}": text += "\\f"
            case _ where scalar.value < 0x20: text += String(format: "\\u%04x", scalar.value)
            default: text.unicodeScalars.append(scalar)
            }
        }
        return text + "\""
    }

    private static func decode(_ raw: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data("[\(raw)]".utf8)) as? [String])?.first
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0

        mutating func skipSpace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }

        private func peek() throws -> UInt8 {
            guard index < bytes.count else { throw Invalid() }
            return bytes[index]
        }

        private mutating func expect(_ byte: UInt8) throws {
            guard try peek() == byte else { throw Invalid() }
            index += 1
        }

        mutating func value() throws -> JSONNode {
            skipSpace()
            switch try peek() {
            case UInt8(ascii: "{"):
                index += 1
                var members: [(key: String, value: JSONNode)] = []
                skipSpace()
                if try peek() == UInt8(ascii: "}") {
                    index += 1
                    return .object(members)
                }
                while true {
                    skipSpace()
                    guard let key = JSONNode.decode(try string().raw) else { throw Invalid() }
                    skipSpace()
                    try expect(UInt8(ascii: ":"))
                    members.append((key, try value()))
                    skipSpace()
                    if try peek() == UInt8(ascii: ",") {
                        index += 1
                    } else {
                        try expect(UInt8(ascii: "}"))
                        return .object(members)
                    }
                }
            case UInt8(ascii: "["):
                index += 1
                var items: [JSONNode] = []
                skipSpace()
                if try peek() == UInt8(ascii: "]") {
                    index += 1
                    return .array(items)
                }
                while true {
                    items.append(try value())
                    skipSpace()
                    if try peek() == UInt8(ascii: ",") {
                        index += 1
                    } else {
                        try expect(UInt8(ascii: "]"))
                        return .array(items)
                    }
                }
            case UInt8(ascii: "\""):
                let (raw, range) = try string()
                return .scalar(raw, at: range)
            default:
                let start = index
                while index < bytes.count, !Array(",]} \t\n\r".utf8).contains(bytes[index]) { index += 1 }
                guard index > start else { throw Invalid() }
                return .scalar(String(decoding: bytes[start..<index], as: UTF8.self), at: start..<index)
            }
        }

        private mutating func string() throws -> (raw: String, range: Range<Int>) {
            let start = index
            try expect(UInt8(ascii: "\""))
            while try peek() != UInt8(ascii: "\"") {
                index += try peek() == UInt8(ascii: "\\") ? 2 : 1
            }
            index += 1
            return (String(decoding: bytes[start..<index], as: UTF8.self), start..<index)
        }
    }
}
