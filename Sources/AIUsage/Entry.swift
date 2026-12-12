import AppKit
import SwiftUI
import Providers
import UsageCore

@main
struct Entry {
    @MainActor static func main() throws {
        if CommandLine.arguments.contains("--capture-claude") {
            // Only normalized quota fields leave this process. No CLI output or transcript is logged.
            let data = FileHandle.standardInput.readDataToEndOfFile()
            if let rows = try? Quotas.claude(data) {
                let override = ProcessInfo.processInfo.environment["AI_USAGE_CACHE"]
                let cache = override.map { Cache(directory: URL(fileURLWithPath: $0)) } ?? Cache()
                do {
                    if try cache.save(Snapshot(rows: rows), for: .claude), override == nil {
                        Signals.post(Signals.claudeUpdated)
                    }
                } catch { exit(1) }
            }
            exit(0)
        }

        if CommandLine.arguments.contains("--capture-agy") {
            // Only normalized quota fields leave this process. No CLI output or transcript is logged.
            let data = FileHandle.standardInput.readDataToEndOfFile()
            let now = Date()
            if let quota = try? Quotas.googleStatusLine(data, at: now) {
                let override = ProcessInfo.processInfo.environment["AI_USAGE_CACHE"]
                let cache = override.map { Cache(directory: URL(fileURLWithPath: $0)) } ?? Cache()
                do {
                    let snapshot = Snapshot(at: now, rows: quota.rows)
                    if try cache.merge(snapshot, for: .antigravity, dropping: quota.dropped,
                                       arrange: Quotas.arrangeGoogle), override == nil {
                        Signals.post(Signals.antigravityUpdated)
                    }
                } catch { exit(1) }
            }
            exit(0)
        }

        if CommandLine.arguments.contains("--notify-codex") {
            // Never read, log or store hook stdin. Signal the running app only and return {}.
            if ProcessInfo.processInfo.environment["AI_USAGE_NO_NOTIFY"] == nil {
                Signals.post(Signals.codexRefresh)
            }
            print("{}")
            exit(0)
        }

        if CommandLine.arguments.contains("--relocate") {
            do {
                print(try Relocation.install(Bundle.main.bundleURL, home: Integrations.home).path)
                exit(0)
            } catch {
                print("Couldn’t put AI Usage in ~/Applications. Another item may be in the way.")
                exit(1)
            }
        }

        for (flag, connect) in [("--connect", true), ("--disconnect", false)]
        where CommandLine.arguments.contains(flag) {
            let report = connect ? Integrations.current.connect() : Integrations.current.disconnect()
            report.messages.forEach { print($0) }
            exit(report.failed ? 1 : 0)
        }

        if CommandLine.arguments.contains("--check") {
            var complete = true
            for provider in Provider.allCases {
                do {
                    let snapshot: Snapshot
                    if provider == .claude {
                        guard let saved = Cache().load(.claude) else {
                            print("Claude Code: awaiting a status line reading")
                            complete = false
                            continue
                        }
                        snapshot = saved
                    } else {
                        snapshot = try Commands().read(provider)
                    }
                    let now = Date()
                    let current = snapshot.rows.filter { !$0.expired(at: now) }
                    let stale = snapshot.stale(at: now)
                    print("\(provider.name): \(current.count) unexpired windows" + (stale ? " (stale)" : ""))
                    if current.isEmpty || stale { complete = false }
                } catch {
                    print("\(provider.name): " + Monitor.message(for: error, provider: provider))
                    complete = false
                }
            }
            exit(complete ? 0 : 1)
        }

        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--preview"), index + 1 < CommandLine.arguments.count {
            try renderPreview(at: CommandLine.arguments[index + 1])
            exit(0)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--preview-states"),
           index + 1 < CommandLine.arguments.count {
            try renderStatePreview(at: CommandLine.arguments[index + 1])
            exit(0)
        }
        #endif

        Relocation.relaunchFromApplications()
        UsageApp.main()
    }
}

extension Integrations {
    /// The shell commands written to the CLIs use `$HOME`, so the same variable decides where to look.
    static var home: URL {
        ProcessInfo.processInfo.environment["HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
    }

    static var current: Integrations { Integrations(home: home, bundle: Bundle.main.bundleURL) }
}
