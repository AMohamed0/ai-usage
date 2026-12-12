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
        equal(rows.map(\.group), ["Gemini Models", "Gemini Models", "Other models"])
        equal(rows.map(\.label), ["5 hours", "Weekly", "Daily"])
        equal(rows[0].percent, 0)
        check(rows[0].exhausted)
        equal(rows[1].percent, 82.8)
        equal(rows[2].count, 12)
        equal(rows[2].reset, now.addingTimeInterval(900))

        // Normalize 3P / Claude & GPT group name and place Gemini Models first with 5h before Weekly.
        let payload = """
        {"status":"SUCCESS","command":{"data":{"groups":[
          {"name":"Claude / GPT Models","buckets":[
            {"window":"weekly","remaining_fraction":0.6},
            {"window":"5h","remaining_fraction":0.9}
          ]},
          {"name":"Gemini Models","buckets":[
            {"window":"weekly","remaining_fraction":0.8},
            {"window":"5h","remaining_fraction":0.7}
          ]}
        ]}}}
        """
        let normalized = try Quotas.google(Data(payload.utf8), at: now)
        equal(normalized.map(\.group), [
            "Gemini Models", "Gemini Models",
            "Claude & GPT via Google", "Claude & GPT via Google"
        ])
        equal(normalized.map(\.label), ["5 hours", "Weekly", "5 hours", "Weekly"])
    }

    func testGoogleStatusLine() throws {
        let now = Date(timeIntervalSince1970: 1700000000)
        let parsed = try Quotas.googleStatusLine(fixture("agy-statusline"), at: now)
        equal(parsed.dropped, [])
        equal(parsed.rows.map(\.group), [
            "Gemini Models", "Gemini Models",
            "Claude & GPT via Google", "Claude & GPT via Google"
        ])
        equal(parsed.rows.map(\.label), ["5 hours", "Weekly", "5 hours", "Weekly"])
        equal(parsed.rows[0].percent, 0)
        check(parsed.rows[0].exhausted)
        check(parsed.rows[0].reset == nil)
        equal(parsed.rows[1].percent, 82.8)
        check(parsed.rows[1].reset != nil)
        equal(parsed.rows[2].percent, 45)
        check(parsed.rows[2].reset != nil)
        equal(parsed.rows[3].count, 12)
        equal(parsed.rows[3].reset, now.addingTimeInterval(900))

        // Disabled buckets are dropped, and a bucket without an amount is left alone.
        let withDisabled = """
        {"quota":{
          "gemini-5h":{"remaining_fraction":0.75},
          "gemini-weekly":{"reset_in_seconds":60},
          "3p-5h":{"disabled":true},
          "3p-weekly":{"disabled":true}
        }}
        """
        let partial = try Quotas.googleStatusLine(Data(withDisabled.utf8), at: now)
        equal(partial.rows.map(\.key), [Window.key(group: "Gemini Models", label: "5 hours")])
        equal(partial.dropped, [Window.key(group: "Claude & GPT via Google", label: "5 hours"),
                                Window.key(group: "Claude & GPT via Google", label: "Weekly")])

        // Merged windows from several readings return to the display order.
        let shuffled = try [("Claude & GPT via Google", "Weekly"), ("Gemini Models", "Weekly"),
                            ("Claude & GPT via Google", "5 hours"), ("Gemini Models", "5 hours")]
            .map { try Window(group: $0.0, label: $0.1, percent: 50) }
        equal(Quotas.arrangeGoogle(shuffled).map(\.key), parsed.rows.map(\.key))

        // Invalid or all-disabled payloads are rejected.
        expectError(try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"disabled":true}}}"#.utf8), at: now))
        expectError(try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"remaining_fraction":1.5}}}"#.utf8), at: now))
        expectError(try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{}}}"#.utf8), at: now))
        expectError(try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_time":"bad"}}}"#.utf8), at: now))
        expectError(try Quotas.googleStatusLine(Data(#"{"model":"gemini"}"#.utf8), at: now))
    }

    func testCodex() throws {
        let rows = try Quotas.codex(fixture("codex"))
        equal(rows.map(\.percent), [83, 20, 0])
        equal(rows.map(\.label), ["5 hours", "Weekly", "Daily"])
        equal(rows.last?.group, "Reviews")
        let legacy = #"{"result":{"rateLimits":{"secondary":{"usedPercent":22}}}}"#
        equal(try Quotas.codex(Data(legacy.utf8)).first?.percent, 78)
        // Reorders 5 hours before Weekly even if reversed in payload.
        let reversed = #"{"result":{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":10080},"secondary":{"usedPercent":10,"windowDurationMins":300}}}}"#
        equal(try Quotas.codex(Data(reversed.utf8)).map(\.label), ["5 hours", "Weekly"])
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
