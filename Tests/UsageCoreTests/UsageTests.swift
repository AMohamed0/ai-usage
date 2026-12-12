import Foundation
import UsageCore

final class UsageTests {
    let now = Date(timeIntervalSince1970: 1700000000)

    func testCountdown() {
        equal(countdown(0), "Expired")
        equal(countdown(10), "<1m")
        equal(countdown(7200 + 120), "2h 2m")
        equal(countdown(90000), "1d 1h")
    }

    func testExpiryAndLow() throws {
        let row = try Window(label: "Weekly", percent: 20, reset: now)
        check(row.low)
        reject(row.exhausted)
        check(row.expired(at: now))
        reject(row.expired(at: now.addingTimeInterval(-1)))
        let zeroPercent = try Window(label: "5 hours", percent: 0)
        check(zeroPercent.exhausted)
        check(zeroPercent.low)
        let zeroCount = try Window(label: "Daily", count: 0)
        check(zeroCount.exhausted)
        let nonZeroCount = try Window(label: "Daily", count: 2)
        reject(nonZeroCount.exhausted)
        expectError(try Window(label: "Daily", percent: 101))
        expectError(try Window(label: "Daily", percent: -1))
        expectError(try Window(label: "Daily"))
    }

    func testCache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = Cache(directory: dir)
        let snapshot = Snapshot(at: now, rows: [try Window(label: "Weekly", percent: 10)])
        check(try cache.save(snapshot, for: .codex))
        check(cache.load(.claude) == nil)
        equal(cache.load(.codex), snapshot)
        check(snapshot.stale(at: now.addingTimeInterval(601)))
        // Decline stale overwrite.
        let older = Snapshot(at: now.addingTimeInterval(-30), rows: [try Window(label: "Weekly", percent: 99)])
        reject(try cache.save(older, for: .codex))
        equal(cache.load(.codex), snapshot)
    }

    func testPartialMergeAndTimestamps() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = Cache(directory: dir)
        let initial = Snapshot(at: now, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 80),
            try Window(group: "Gemini Models", label: "Weekly", percent: 40),
            try Window(group: "Claude & GPT via Google", label: "5 hours", percent: 50)
        ])
        check(try cache.save(initial, for: .antigravity))
        // Minimal JSON: a full snapshot omits updatedAt.
        let rawInitial = try String(contentsOf: dir.appendingPathComponent("antigravity.json"), encoding: .utf8)
        reject(rawInitial.contains("updatedAt"))

        // A reading for one window keeps the others, in the same group too, with their capture time.
        let later = now.addingTimeInterval(120)
        let partial = Snapshot(at: later, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 70)
        ])
        check(try cache.merge(partial, for: .antigravity))
        guard let merged = cache.load(.antigravity) else { fatalError("Expected merged snapshot") }
        equal(merged.at, later)
        equal(merged.rows.map(\.percent), [70, 40, 50])
        equal(merged.rows.map(\.updatedAt), [nil, now, now])
        reject(merged.rows[0].stale(at: now.addingTimeInterval(601), fallback: merged.at))
        check(merged.rows[1].stale(at: now.addingTimeInterval(601), fallback: merged.at))

        // Decline a partial reading older than the cache.
        let stalePartial = Snapshot(at: now.addingTimeInterval(60), rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 99)
        ])
        reject(try cache.merge(stalePartial, for: .antigravity))
        equal(cache.load(.antigravity)?.rows[0].percent, 70)

        // A dropped window is removed, kept windows retain their first capture time,
        // and the caller's arrangement is applied.
        let evenLater = later.addingTimeInterval(60)
        let update = Snapshot(at: evenLater, rows: [
            try Window(group: "Gemini Models", label: "5 hours", percent: 65)
        ])
        let dropped = [Window.key(group: "Claude & GPT via Google", label: "5 hours")]
        check(try cache.merge(update, for: .antigravity, dropping: Set(dropped)) { $0.reversed() })
        equal(cache.load(.antigravity)?.rows.map(\.label), ["Weekly", "5 hours"])
        equal(cache.load(.antigravity)?.rows.map(\.updatedAt), [now, nil])

        // A reading stamped in the future, after a clock change, does not block current ones.
        let future = Snapshot(at: Date().addingTimeInterval(3600), rows: update.rows)
        let current = Snapshot(rows: partial.rows)
        check(try cache.save(future, for: .codex))
        check(try cache.save(current, for: .codex))
        check(try cache.merge(current, for: .codex))
        equal(cache.load(.codex), current)
    }
}
