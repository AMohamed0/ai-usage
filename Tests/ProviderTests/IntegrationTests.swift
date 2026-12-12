import Foundation
import Testing
@testable import Providers

@Suite struct IntegrationTests {
    let home: URL
    let manager = FileManager.default
    let executable = "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance"

    init() throws {
        home = manager.temporaryDirectory.appendingPathComponent("clearance-" + UUID().uuidString)
        for directory in [".claude", ".codex", ".gemini/antigravity-cli", "dotfiles"] {
            try manager.createDirectory(at: home.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
    }

    private var installed: Integrations {
        Integrations(home: home, bundle: home.appendingPathComponent("Applications/Clearance.app"))
    }

    private func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    /// What a run reported about Claude Code alone.
    private func claude(_ report: Integrations.Report) -> [String] {
        report.messages.filter { $0.contains("Claude") }
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: url(path), encoding: .utf8)
    }

    private func write(_ text: String, to path: String) throws {
        try text.write(to: url(path), atomically: true, encoding: .utf8)
    }

    private func object(_ path: String) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url(path))) as? NSDictionary)
    }

    private let claudePath = ".claude/settings.json"
    private let codexPath = ".codex/hooks.json"
    private let agyPath = ".gemini/antigravity-cli/settings.json"

    private let claudeOriginal = """
    {
        "note": "caf\\u00e9 ☕ a\\/b",
        "statusLine": {"type": "command", "command": "input=$(cat); printf \\"%s\\" \\"$input\\""},
        "limit": 1.50
    }
    """

    private let codexOriginal = """
    {
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo existing-stop"
              }
            ]
          }
        ],
        "PreToolUse": []
      },
      "zeta": 1.0,
      "alpha": true
    }

    """

    private let agyOriginal = """
    {
      "theme": "dark",
      "accent": "\\u00e9"
    }

    """

    @Test func commandsMatchExpectedShape() {
        #expect(Integrations.claudeHook(executable) == #"if [ -x "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" ]; then printf '%s' "$input" | "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" --capture-claude >/dev/null 2>&1 || true; fi; "#)
        #expect(Integrations.codexCommand(executable) == #"if [ -x "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" ]; then "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" --notify-codex >/dev/null 2>&1 || true; fi; printf '{}\n'"#)
        #expect(Integrations.antigravityCommand(executable) == #"if [ -x "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" ]; then "$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" --capture-agy >/dev/null 2>&1 || true; fi"#)
    }

    @Test func connectsAndRestoresEveryFileThroughSymlinks() throws {
        for (path, text) in [(claudePath, claudeOriginal), (codexPath, codexOriginal), (agyPath, agyOriginal)] {
            let target = url("dotfiles/" + path.replacingOccurrences(of: "/", with: "-"))
            try text.write(to: target, atomically: true, encoding: .utf8)
            try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
            try manager.createSymbolicLink(at: url(path), withDestinationURL: target)
        }

        let first = installed.connect()
        #expect(!first.failed)
        #expect(first.messages == ["Updated Claude status line.", "Updated Codex Stop hook.",
                                   "Updated Antigravity status line."])
        #expect(installed.connect().messages.isEmpty)

        let command = try #require((try object(claudePath)["statusLine"] as? NSDictionary)?["command"] as? String)
        #expect(command == "input=$(cat); " + Integrations.claudeHook(executable) + #"printf "%s" "$input""#)
        // Everything outside the command keeps its own spelling.
        #expect(try read(claudePath).contains(#""note": "caf\u00e9 ☕ a\/b""#))
        #expect(try read(claudePath).contains(#""limit": 1.50"#))

        let stop = try #require(((try object(codexPath)["hooks"] as? NSDictionary)?["Stop"]) as? [NSDictionary])
        #expect(stop.count == 2)
        #expect(((stop[1]["hooks"] as? [NSDictionary])?.first?["command"] as? String) == Integrations.codexCommand(executable))
        // Keys stay in the order the file had, and numbers keep their text.
        let codex = try read(codexPath)
        #expect(try #require(codex.range(of: "\"zeta\": 1.0")).lowerBound < (try #require(codex.range(of: "\"alpha\""))).lowerBound)

        let line = try #require(try object(agyPath)["statusLine"] as? NSDictionary)
        #expect(line["command"] as? String == Integrations.antigravityCommand(executable))
        #expect(line["stack_with_default"] as? Bool == true)
        #expect(try read(agyPath).contains(#""accent": "\u00e9""#))

        let removed = installed.disconnect()
        #expect(!removed.failed && removed.messages.count == 3)
        #expect(installed.disconnect().messages.isEmpty)
        for (path, text) in [(claudePath, claudeOriginal), (codexPath, codexOriginal), (agyPath, agyOriginal)] {
            #expect(try read(path) == text)
            let attributes = try manager.attributesOfItem(atPath: url(path).path)
            #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
            let target = url(path).resolvingSymlinksInPath().path
            #expect(try manager.attributesOfItem(atPath: target)[.posixPermissions] as? Int == 0o644)
        }
        #expect(try manager.contentsOfDirectory(atPath: url("dotfiles").path).count == 3)
    }

    @Test func createsMissingFilesOnlyInsideExistingFolders() throws {
        let report = installed.connect()
        #expect(!report.failed)
        #expect(report.changed)
        #expect(report.messages == ["Updated Claude status line.", "Updated Codex Stop hook.",
                                    "Updated Antigravity status line."])
        for path in [claudePath, codexPath, agyPath] {
            #expect(try manager.attributesOfItem(atPath: url(path).path)[.posixPermissions] as? Int == 0o600)
        }
        #expect(installed.disconnect().messages.count == 3)
        for path in [claudePath, codexPath, agyPath] { #expect(try read(path) == "{}\n") }

        for folder in [".claude", ".codex", ".gemini"] { try manager.removeItem(at: url(folder)) }
        #expect(installed.connect().messages == [
            "Claude config directory absent. Skipped status line integration.",
            "Codex config directory absent. Skipped Stop hook integration.",
            "Antigravity config directory absent. Skipped status line integration."
        ])
        #expect(!manager.fileExists(atPath: url(".codex").path))
        #expect(!installed.alreadyConnected)
    }

    @Test func leavesOtherPeoplesSettingsAlone() throws {
        let files = [
            (claudePath, #"{"statusLine": {"type": "widget", "command": "my-status-line"}}"#),
            (codexPath, #"{"hooks": {"Stop": "not-a-list"}}"#),
            (agyPath, #"{"statusLine": {"type": "command", "command": "echo custom", "stack_with_default": false}}"#)
        ]
        for (path, text) in files { try write(text, to: path) }
        #expect(installed.connect().messages == [
            "Unrecognized Claude status line. Left it unchanged.",
            "Unexpected Codex Stop hooks format. Left it unchanged.",
            "Existing Antigravity status line left unchanged."
        ])
        #expect(installed.disconnect().messages.isEmpty)
        for (path, text) in files { #expect(try read(path) == text) }

        try write("{ not json", to: claudePath)
        try write("[1, 2]", to: codexPath)
        try manager.removeItem(at: url(agyPath))
        try manager.createSymbolicLink(at: url(agyPath), withDestinationURL: url("dotfiles/missing.json"))
        #expect(installed.connect().messages == [
            "Invalid Claude settings JSON. Left it unchanged.",
            "Unexpected Codex hooks format. Left it unchanged.",
            "Antigravity settings symlink target is missing. Left it unchanged."
        ])
        #expect(try read(claudePath) == "{ not json")
        #expect(try read(codexPath) == "[1, 2]")
    }

    @Test func keepsFieldsTheCLIsAddAndOtherHooksInTheSameEntry() throws {
        try write(codexOriginal, to: codexPath)
        try write(agyOriginal, to: agyPath)
        _ = installed.connect()

        // Codex and Antigravity may add fields to our entries, and a user may add a hook beside ours.
        var codex = try read(codexPath)
        codex = codex.replacingOccurrences(of: "\"type\": \"command\",\n            \"command\": \"if",
                                           with: "\"timeout\": 30,\n            \"type\": \"command\",\n            \"command\": \"if")
        try write(codex, to: codexPath)
        try write(try read(agyPath).replacingOccurrences(of: "\"stack_with_default\": true",
                                                         with: "\"stack_with_default\": true,\n    \"padding\": 0"), to: agyPath)
        #expect(try read(codexPath).contains("\"timeout\": 30"))
        #expect(installed.connect().messages.isEmpty)

        #expect(installed.disconnect().messages.count == 3)
        #expect(try read(codexPath) == codexOriginal)
        #expect(try read(agyPath) == agyOriginal)
    }

    @Test func extendsAnyClaudeStatusLineAndRestoresIt() throws {
        // A script path, a pipeline with a trailing comment, and a command that reads its input itself.
        let commands = ["~/.claude/statusline.sh --compact", "jq -r .model.display_name | tr a-z A-Z # name",
                        "cat | wc -c; echo done"]
        for command in commands {
            let original = "{\n  \"statusLine\": {\n    \"type\": \"command\",\n    \"padding\": 0,\n    \"command\": "
                + JSONNode.encode(command) + "\n  },\n  \"model\": \"opus\"\n}"
            try write(original, to: claudePath)
            #expect(!installed.alreadyConnected)
            #expect(try read(claudePath) == original)
            #expect(claude(installed.connect()) == ["Updated Claude status line."])
            #expect(installed.alreadyConnected)
            #expect(claude(installed.connect()).isEmpty)

            let wrapped = try #require((try object(claudePath)["statusLine"] as? NSDictionary)?["command"] as? String)
            let wrapper = Integrations.claudeWrapper(executable)
            #expect(wrapped == wrapper.start + command + wrapper.end)
            // Only the command changed in the file.
            #expect(try read(claudePath) == original.replacingOccurrences(of: JSONNode.encode(command),
                                                                          with: JSONNode.encode(wrapped)))

            // The copy in the other Applications folder takes the wrapper over, and either removes it.
            let system = Integrations(home: home, bundle: URL(fileURLWithPath: "/Applications/Clearance.app"))
            #expect(claude(system.connect()) == ["Updated Claude status line."])
            #expect(try !read(claudePath).contains("$HOME/Applications"))
            #expect(claude(installed.disconnect()) == ["Updated Claude status line."])
            #expect(try read(claudePath) == original)
        }
    }

    @Test func addsAClaudeStatusLineWhereThereIsNone() throws {
        // No trailing newline, as Claude Code writes the file.
        let original = "{\n  \"model\": \"opus\",\n  \"limit\": 1.50\n}"
        try write(original, to: claudePath)
        #expect(claude(installed.connect()) == ["Updated Claude status line."])
        let line = try #require(try object(claudePath)["statusLine"] as? NSDictionary)
        #expect(line == ["type": "command", "command": Integrations.claudeCommand(executable)])
        #expect(try read(claudePath).hasPrefix("{\n  \"model\": \"opus\",\n  \"limit\": 1.50,\n  \"statusLine\""))
        #expect(claude(installed.connect()).isEmpty)

        let system = Integrations(home: home, bundle: URL(fileURLWithPath: "/Applications/Clearance.app"))
        #expect(claude(system.connect()) == ["Updated Claude status line."])
        #expect(try !read(claudePath).contains("$HOME/Applications"))
        #expect(claude(system.disconnect()) == ["Updated Claude status line."])
        #expect(try read(claudePath) == original)
    }

    @Test func leavesAClaudeStatusLineTheShellRejects() throws {
        for command in ["echo 'unterminated", "", "if true; then echo"] {
            let original = #"{"statusLine": {"type": "command", "command": "# + JSONNode.encode(command) + "}}"
            try write(original, to: claudePath)
            #expect(claude(installed.connect())
                    == ["Claude status line is not a shell command this app can extend. Left it unchanged."])
            #expect(try read(claudePath) == original)
        }
    }

    @Test func migratesAndRemovesLegacyClaudeWrapper() throws {
        let command = "while read line; do echo \"$line\"; done"
        let legacy = Integrations.claudeWrapper(executable, legacy: true)
        let encoded = JSONNode.encode(legacy.start + command + legacy.end)
        let original = #"{"statusLine":{"type":"command","command":"# + encoded + "}}"
        try write(original, to: claudePath)
        #expect(installed.connect().changed)
        let current = Integrations.claudeWrapper(executable)
        let updated = try #require(try object(claudePath)["statusLine"] as? NSDictionary)
        #expect(updated["command"] as? String == current.start + command + current.end)
        #expect(installed.disconnect().changed)
        #expect(try read(claudePath) == original.replacingOccurrences(of: encoded, with: JSONNode.encode(command)))
    }

    @Test func failedDisconnectStillRemovesOtherCommands() throws {
        _ = installed.connect()
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url(".claude").path)
        let report = installed.disconnect()
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url(".claude").path)
        #expect(report.failed && report.changed)
        #expect(report.errors == ["Couldn’t write Claude settings."])
        #expect(try read(codexPath) == "{}\n")
        #expect(try read(agyPath) == "{}\n")
        #expect(!installed.disconnect().failed)
        #expect(try read(claudePath) == "{}\n")
    }

    @Test func refusesToConnectOutsideApplications() throws {
        try write(claudeOriginal, to: claudePath)
        let stray = Integrations(home: home, bundle: home.appendingPathComponent("Downloads/Clearance.app"))
        #expect(!stray.canConnect)
        let report = stray.connect()
        #expect(report.failed && report.messages.count == 1)
        #expect(try read(claudePath) == claudeOriginal)
        #expect(!manager.fileExists(atPath: url(codexPath).path))
    }

    @Test func followsTheAppToTheOtherApplicationsFolder() throws {
        try write(claudeOriginal, to: claudePath)
        try write(codexOriginal, to: codexPath)
        try write(agyOriginal, to: agyPath)
        _ = installed.connect()

        let system = Integrations(home: home, bundle: URL(fileURLWithPath: "/Applications/Clearance.app"))
        #expect(system.canConnect)
        #expect(system.connect().messages.count == 3)
        #expect(system.connect().messages.isEmpty)
        let path = "/Applications/Clearance.app/Contents/MacOS/Clearance"
        for file in [claudePath, codexPath, agyPath] {
            let text = try read(file)
            #expect(text.contains("\\\"\(path)\\\" --"))
            #expect(!text.contains("$HOME/Applications"))
        }
        let stop = try #require(((try object(codexPath)["hooks"] as? NSDictionary)?["Stop"]) as? [NSDictionary])
        #expect(stop.count == 2)

        // Either copy removes the commands, wherever they point.
        #expect(installed.disconnect().messages.count == 3)
        #expect(try read(claudePath) == claudeOriginal)
        #expect(try read(codexPath) == codexOriginal)
        #expect(try read(agyPath) == agyOriginal)
    }

    @Test func migratesAndRemovesLegacyAIUsageCommands() throws {
        let legacyExec = "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage"
        let claudeLegacy = #"{"statusLine":{"type":"command","command":"# + JSONNode.encode("input=$(cat); " + Integrations.claudeHook(legacyExec) + #"printf "%s" "$input""#) + "}}"
        let codexLegacy = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo existing"}]},{"hooks":[{"type":"command","command":"# + JSONNode.encode(Integrations.codexCommand(legacyExec)) + "}]}]}}\n"
        let agyLegacy = #"{"statusLine":{"type":"command","command":"# + JSONNode.encode(Integrations.antigravityCommand(legacyExec)) + #","stack_with_default":true}}"# + "\n"
        try write(claudeLegacy, to: claudePath)
        try write(codexLegacy, to: codexPath)
        try write(agyLegacy, to: agyPath)

        #expect(!installed.alreadyConnected)
        let migrated = installed.connect()
        #expect(!migrated.failed && migrated.messages.count == 3)
        for file in [claudePath, codexPath, agyPath] {
            let text = try read(file)
            #expect(text.contains("Clearance.app/Contents/MacOS/Clearance"))
            #expect(!text.contains("AI Usage.app"))
        }
        let stop = try #require(((try object(codexPath)["hooks"] as? NSDictionary)?["Stop"]) as? [NSDictionary])
        #expect(stop.count == 2)

        // Direct disconnect also cleans up legacy hooks without needing connect first.
        try write(claudeLegacy, to: claudePath)
        try write(codexLegacy, to: codexPath)
        try write(agyLegacy, to: agyPath)
        let removed = installed.disconnect()
        #expect(!removed.failed && removed.messages.count == 3)
        for file in [claudePath, codexPath, agyPath] {
            #expect(try !read(file).contains("AI Usage.app"))
        }
    }

    @Test func rewritingKeepsOrderAndSpelling() throws {
        let node = try JSONNode(parsing: #"{"b": [1.0, "x\u0041", {"z": null, "a": false}], "a": {}, "c": []}"#)
        #expect(node.text() == """
        {
          "b": [
            1.0,
            "x\\u0041",
            {
              "z": null,
              "a": false
            }
          ],
          "a": {},
          "c": []
        }
        """)
        #expect(node["b"]?.items?[1].string == "xA")
        #expect(node["missing"] == nil)
        #expect(node.setting("a", to: .string("q\"\n")).text().contains(#""a": "q\"\n""#))
        #expect(throws: JSONNode.Invalid.self) { try JSONNode(parsing: #"{"a": 1,}"#) }
        #expect(throws: JSONNode.Invalid.self) { try JSONNode(parsing: "") }
    }
}

extension JSONNode: Equatable {
    public static func == (left: JSONNode, right: JSONNode) -> Bool { left.text() == right.text() }
}
