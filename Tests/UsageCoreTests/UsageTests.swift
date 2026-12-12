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
        check(row.expired(at: now))
        reject(row.expired(at: now.addingTimeInterval(-1)))
        expectError(try Window(label: "Daily", percent: 101))
        expectError(try Window(label: "Daily", percent: -1))
        expectError(try Window(label: "Daily"))
    }

    func testCache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = Cache(directory: dir)
        let snapshot = Snapshot(at: now, rows: [try Window(label: "Weekly", percent: 10)])
        try cache.save(snapshot, for: .codex)
        check(cache.load(.claude) == nil)
        equal(cache.load(.codex), snapshot)
        check(snapshot.stale(at: now.addingTimeInterval(601)))
    }
}
