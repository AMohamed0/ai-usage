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
                let cache = ProcessInfo.processInfo.environment["AI_USAGE_CACHE"].map {
                    Cache(directory: URL(fileURLWithPath: $0))
                } ?? Cache()
                do { try cache.save(Snapshot(rows: rows), for: .claude) }
                catch { exit(1) }
            }
            exit(0)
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
        #endif

        UsageApp.main()
    }
}
