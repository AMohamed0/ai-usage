import Foundation
import Testing
import UsageCore
import Providers

@Suite struct ParserTests {
    func fixture(_ name: String) throws -> Data {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: tests.appendingPathComponent("Fixtures/\(name).json"))
    }

    @Test func google() throws {
        let now = Date()
        let rows = try Quotas.google(fixture("agy"), at: now)
        #expect(rows.count == 3)
        #expect(rows.map(\.group) == ["Gemini Models", "Gemini Models", "Other models"])
        #expect(rows.map(\.label) == ["5 hours", "Weekly", "Daily"])
        #expect(rows[0].percent == 0)
        #expect(rows[0].exhausted)
        #expect(rows[1].percent == 82.8)
        #expect(rows[2].count == 12)
        #expect(rows[2].reset == now.addingTimeInterval(900))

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
        #expect(normalized.map(\.group) == [
            "Gemini Models", "Gemini Models",
            "Claude & GPT via Google", "Claude & GPT via Google"
        ])
        #expect(normalized.map(\.label) == ["5 hours", "Weekly", "5 hours", "Weekly"])
    }

    @Test func fullReadingDoesNotRestoreDisabledWindows() throws {
        let payload = """
        {"status":"SUCCESS","command":{"data":{"groups":[
          {"name":"Gemini Models","buckets":[
            {"window":"weekly","disabled":true,"remaining_fraction":0.6},
            {"window":"5h","disabled":true}
          ]}
        ]}}}
        """
        #expect(try Quotas.google(Data(payload.utf8), at: Date()).isEmpty)
    }

    @Test func googleStatusLine() throws {
        let now = Date(timeIntervalSince1970: 1700000000)
        let parsed = try Quotas.googleStatusLine(fixture("agy-statusline"), at: now)
        #expect(parsed.dropped == [])
        #expect(parsed.rows.map(\.group) == [
            "Gemini Models", "Gemini Models",
            "Claude & GPT via Google", "Claude & GPT via Google"
        ])
        #expect(parsed.rows.map(\.label) == ["5 hours", "Weekly", "5 hours", "Weekly"])
        #expect(parsed.rows[0].percent == 0)
        #expect(parsed.rows[0].exhausted)
        #expect(parsed.rows[0].reset == nil)
        #expect(parsed.rows[1].percent == 82.8)
        #expect(parsed.rows[1].reset != nil)
        #expect(parsed.rows[2].percent == 45)
        #expect(parsed.rows[2].reset != nil)
        #expect(parsed.rows[3].count == 12)
        #expect(parsed.rows[3].reset == now.addingTimeInterval(900))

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
        #expect(partial.rows.map(\.key) == [Window.key(group: "Gemini Models", label: "5 hours")])
        #expect(partial.dropped == [Window.key(group: "Claude & GPT via Google", label: "5 hours"),
                                Window.key(group: "Claude & GPT via Google", label: "Weekly")])

        // Merged windows from several readings return to the display order.
        let shuffled = try [("Claude & GPT via Google", "Weekly"), ("Gemini Models", "Weekly"),
                            ("Claude & GPT via Google", "5 hours"), ("Gemini Models", "5 hours")]
            .map { try Window(group: $0.0, label: $0.1, percent: 50) }
        #expect(Quotas.arrangeGoogle(shuffled).map(\.key) == parsed.rows.map(\.key))

        // A disabled window is an explicit removal, even if no replacement arrived.
        let removed = try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"disabled":true}}}"#.utf8), at: now)
        #expect(removed.rows.isEmpty)
        #expect(removed.dropped == [Window.key(group: "Gemini Models", label: "5 hours")])
        #expect(throws: (any Error).self) { try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"remaining_fraction":1.5}}}"#.utf8), at: now) }
        #expect(throws: (any Error).self) { try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{}}}"#.utf8), at: now) }
        #expect(throws: (any Error).self) { try Quotas.googleStatusLine(Data(#"{"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_time":"bad"}}}"#.utf8), at: now) }
        #expect(throws: (any Error).self) { try Quotas.googleStatusLine(Data(#"{"model":"gemini"}"#.utf8), at: now) }
    }

    @Test func codex() throws {
        let rows = try Quotas.codex(fixture("codex"))
        #expect(rows.map(\.percent) == [83, 20, 0])
        #expect(rows.map(\.label) == ["5 hours", "Weekly", "Daily"])
        #expect(rows.last?.group == "Reviews")
        let legacy = #"{"result":{"rateLimits":{"secondary":{"usedPercent":22}}}}"#
        #expect(try Quotas.codex(Data(legacy.utf8)).first?.percent == 78)
        // Reorders 5 hours before Weekly even if reversed in payload.
        let reversed = #"{"result":{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":10080},"secondary":{"usedPercent":10,"windowDurationMins":300}}}}"#
        #expect(try Quotas.codex(Data(reversed.utf8)).map(\.label) == ["5 hours", "Weekly"])
    }

    @Test func claude() throws {
        let rows = try Quotas.claude(fixture("claude"))
        #expect(rows.map(\.percent) == [84.7, 28])
        #expect(rows.first?.reset == Date(timeIntervalSince1970: 1893456000))
        let weekly = #"{"rate_limits":{"seven_day":{"used_percentage":100}}}"#
        #expect(try Quotas.claude(Data(weekly.utf8)).first?.percent == 0)
    }

    @Test func unavailable() {
        #expect(throws: (any Error).self) { try Quotas.codex(Data(#"{"error":{"code":401}}"#.utf8)) }
        #expect(throws: (any Error).self) { try Quotas.google(Data("{}".utf8), at: Date()) }
        #expect(throws: (any Error).self) { try Quotas.claude(Data(#"{"context_window":{"used_percentage":99}}"#.utf8)) }
        #expect(throws: (any Error).self) { try Quotas.claude(Data(#"{"rate_limits":{"five_hour":{"used_percentage":200}}}"#.utf8)) }
    }
}
