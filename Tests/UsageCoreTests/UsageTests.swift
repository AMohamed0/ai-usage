import Foundation
import Testing
import UsageCore

@Suite struct UsageTests {
    let now = Date(timeIntervalSince1970: 1700000000)

    @Test func removalOnlyEventsKeepOtherAgesAndClearTheLastWindow() throws {
        let a = try Window(label: "Daily", percent: 60)
        let b = try Window(label: "Weekly", percent: 40)
        let first = Snapshot(at: now, rows: [a, b])
        let drop = Snapshot(at: now.addingTimeInterval(90), rows: [])
        let partial = try #require(first.mergingPartial(drop, dropping: [a.key]))
        #expect(partial.rows == [b.withUpdatedAt(now)])
        let empty = try #require(partial.mergingPartial(drop, dropping: [b.key]))
        #expect(empty.rows.isEmpty)
        #expect(empty.mergingPartial(first) == nil)
    }

    @Test func countdownText() {
        #expect(countdown(0) == "Expired")
        #expect(countdown(10) == "<1m")
        #expect(countdown(7200 + 120) == "2h 2m")
        #expect(countdown(90000) == "1d 1h")
    }

    @Test func expiryAndLow() throws {
        let row = try Window(label: "Weekly", percent: 20, reset: now)
        #expect(row.low)
        #expect(!row.exhausted)
        #expect(row.expired(at: now))
        #expect(!row.expired(at: now.addingTimeInterval(-1)))
        let zeroPercent = try Window(label: "5 hours", percent: 0)
        #expect(zeroPercent.exhausted)
        #expect(zeroPercent.low)
        let zeroCount = try Window(label: "Daily", count: 0)
        #expect(zeroCount.exhausted)
        let nonZeroCount = try Window(label: "Daily", count: 2)
        #expect(!nonZeroCount.exhausted)
        #expect(throws: (any Error).self) { try Window(label: "Daily", percent: 101) }
        #expect(throws: (any Error).self) { try Window(label: "Daily", percent: -1) }
        #expect(throws: (any Error).self) { try Window(label: "Daily") }
    }

    @Test func cache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = Cache(directory: dir)
        let snapshot = Snapshot(at: now, rows: [try Window(label: "Weekly", percent: 10)])
        #expect(try cache.save(snapshot, for: .codex))
        #expect(cache.load(.claude) == nil)
        #expect(cache.load(.codex) == snapshot)
        #expect(snapshot.stale(at: now.addingTimeInterval(601)))
        // Decline stale overwrite.
        let older = Snapshot(at: now.addingTimeInterval(-30), rows: [try Window(label: "Weekly", percent: 99)])
        #expect(try !cache.save(older, for: .codex))
        #expect(cache.load(.codex) == snapshot)
    }

    @Test func partialMergeAndTimestamps() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = Cache(directory: dir)
        let initial = Snapshot(at: now, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 80),
            try Window(group: "Gemini Models", label: "Weekly", percent: 40),
            try Window(group: "Claude & GPT via Google", label: "5 hours", percent: 50)
        ])
        #expect(try cache.save(initial, for: .antigravity))
        // Minimal JSON: a full snapshot omits updatedAt.
        let rawInitial = try String(contentsOf: dir.appendingPathComponent("antigravity.json"), encoding: .utf8)
        #expect(!rawInitial.contains("updatedAt"))

        // A reading for one window keeps the others, in the same group too, with their capture time.
        let later = now.addingTimeInterval(120)
        let partial = Snapshot(at: later, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 70)
        ])
        #expect(try cache.merge(partial, for: .antigravity))
        let merged = try #require(cache.load(.antigravity))
        #expect(merged.at == later)
        #expect(merged.rows.map(\.percent) == [70, 40, 50])
        #expect(merged.rows.map(\.updatedAt) == [nil, now, now])
        #expect(!merged.rows[0].stale(at: now.addingTimeInterval(601), fallback: merged.at))
        #expect(merged.rows[1].stale(at: now.addingTimeInterval(601), fallback: merged.at))

        // Decline a partial reading older than the cache.
        let stalePartial = Snapshot(at: now.addingTimeInterval(60), rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 99)
        ])
        #expect(try !cache.merge(stalePartial, for: .antigravity))
        #expect(cache.load(.antigravity)?.rows[0].percent == 70)

        // A dropped window is removed, kept windows retain their first capture time,
        // and the caller's arrangement is applied.
        let evenLater = later.addingTimeInterval(60)
        let update = Snapshot(at: evenLater, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 65)
        ])
        let dropped = [Window.key(group: "Claude & GPT via Google", label: "5 hours")]
        #expect(try cache.merge(update, for: .antigravity, dropping: Set(dropped)) { $0.reversed() })
        #expect(cache.load(.antigravity)?.rows.map(\.label) == ["Weekly", "5 hours"])
        #expect(cache.load(.antigravity)?.rows.map(\.updatedAt) == [now, nil])

        // A reading stamped in the future, after a clock change, does not block current ones.
        let future = Snapshot(at: Date().addingTimeInterval(3600), rows: update.rows)
        let current = Snapshot(rows: partial.rows)
        #expect(try cache.save(future, for: .codex))
        #expect(try cache.save(current, for: .codex))
        #expect(try cache.merge(current, for: .codex))
        #expect(cache.load(.codex) == current)
    }
}
