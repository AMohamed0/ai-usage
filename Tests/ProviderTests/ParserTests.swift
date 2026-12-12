import Foundation
import UsageCore
import Providers

final class ParserTests {
    func fixture(_ name: String) throws -> Data {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: tests.appendingPathComponent("Fixtures/\(name).json"))
    }

    func testGoogle() throws {
        let now = Date()
        let rows = try Quotas.google(fixture("agy"), at: now)
        equal(rows.count, 3)
        equal(rows.first?.group, "Gemini Models")
        equal(rows.last?.group, "Other models")
        equal(rows.last?.count, 12)
        equal(rows.last?.reset, now.addingTimeInterval(900))
        check(rows.contains { $0.percent == 0 && $0.reset != nil })
        check(rows.contains { $0.percent == 82.8 && $0.label == "Weekly" })
    }

    func testCodex() throws {
        let rows = try Quotas.codex(fixture("codex"))
        equal(rows.map(\.percent), [83, 20, 0])
        equal(rows.map(\.label), ["5 hours", "Weekly", "Daily"])
        equal(rows.last?.group, "Reviews")
        let legacy = #"{"result":{"rateLimits":{"secondary":{"usedPercent":22}}}}"#
        equal(try Quotas.codex(Data(legacy.utf8)).first?.percent, 78)
    }

    func testClaude() throws {
        let rows = try Quotas.claude(fixture("claude"))
        equal(rows.map(\.percent), [84.7, 28])
        equal(rows.first?.reset, Date(timeIntervalSince1970: 1893456000))
        let weekly = #"{"rate_limits":{"seven_day":{"used_percentage":100}}}"#
        equal(try Quotas.claude(Data(weekly.utf8)).first?.percent, 0)
    }

    func testUnavailable() {
        expectError(try Quotas.codex(Data(#"{"error":{"code":401}}"#.utf8)))
        expectError(try Quotas.google(Data("{}".utf8), at: Date()))
        expectError(try Quotas.claude(Data(#"{"context_window":{"used_percentage":99}}"#.utf8)))
        expectError(try Quotas.claude(Data(#"{"rate_limits":{"five_hour":{"used_percentage":200}}}"#.utf8)))
    }
}
