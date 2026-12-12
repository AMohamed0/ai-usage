import Foundation
import Testing
@testable import Providers

@Suite struct IntegrationTests {
    let home: URL
    let manager = FileManager.default
    let executable = "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage"

    init() throws {
        home = manager.temporaryDirectory.appendingPathComponent("ai-usage-" + UUID().uuidString)
        for directory in [".claude", ".codex", ".gemini/antigravity-cli", "dotfiles"] {
            try manager.createDirectory(at: home.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
    }

    private var installed: Integrations {
        Integrations(home: home, bundle: home.appendingPathComponent("Applications/AI Usage.app"))
    }

    private func url(_ path: String) -> URL { home.appendingPathComponent(path) }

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

    @Test func commandsMatchEarlierInstalls() {
        // Installs made before the app connected itself wrote exactly these strings.
        #expect(Integrations.claudeHook(executable) == #"if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then printf '%s' "$input" | "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --capture-claude >/dev/null 2>&1 || true; fi; "#)
        #expect(Integrations.codexCommand(executable) == #"if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --notify-codex >/dev/null 2>&1 || true; fi; printf '{}\n'"#)
        #expect(Integrations.antigravityCommand(executable) == #"if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --capture-agy >/dev/null 2>&1 || true; fi"#)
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
        #expect(report.messages == ["Claude settings absent. Skipped status line integration.",
                                    "Updated Codex Stop hook.", "Updated Antigravity status line."])
        #expect(try manager.attributesOfItem(atPath: url(codexPath).path)[.posixPermissions] as? Int == 0o600)
        #expect(installed.disconnect().messages.count == 2)
        #expect(try read(codexPath) == "{}\n")
        #expect(try read(agyPath) == "{}\n")

        try manager.removeItem(at: url(".codex"))
        try manager.removeItem(at: url(".gemini"))
        #expect(installed.connect().messages == [
            "Claude settings absent. Skipped status line integration.",
            "Codex config directory absent. Skipped Stop hook integration.",
            "Antigravity config directory absent. Skipped status line integration."
        ])
        #expect(!manager.fileExists(atPath: url(".codex").path))
    }

    @Test func leavesOtherPeoplesSettingsAlone() throws {
        let files = [
            (claudePath, #"{"statusLine": {"type": "command", "command": "my-status-line"}}"#),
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
        #expect(installed.connect().messages == ["Claude settings absent. Skipped status line integration."])

        #expect(installed.disconnect().messages.count == 2)
        #expect(try read(codexPath) == codexOriginal)
        #expect(try read(agyPath) == agyOriginal)
    }

    @Test func refusesToConnectOutsideApplications() throws {
        try write(claudeOriginal, to: claudePath)
        let stray = Integrations(home: home, bundle: home.appendingPathComponent("Downloads/AI Usage.app"))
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

        let system = Integrations(home: home, bundle: URL(fileURLWithPath: "/Applications/AI Usage.app"))
        #expect(system.canConnect)
        #expect(system.connect().messages.count == 3)
        #expect(system.connect().messages.isEmpty)
        let path = "/Applications/AI Usage.app/Contents/MacOS/AIUsage"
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
