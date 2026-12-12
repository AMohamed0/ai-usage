import Foundation
import UsageCore

public enum Quotas {
    private struct Claude: Decodable {
        struct Limit: Decodable {
            let used_percentage: Double
            let resets_at: Double?
        }
        struct Limits: Decodable {
            let five_hour, seven_day: Limit?
        }
        let rate_limits: Limits
    }

    public static func claude(_ data: Data) throws -> [Window] {
        let limits = try JSONDecoder().decode(Claude.self, from: data).rate_limits
        let pairs = [("5 hours", limits.five_hour), ("Weekly", limits.seven_day)]
        let rows = try pairs.compactMap { label, limit -> Window? in
            guard let limit else { return nil }
            return try Window(label: label, percent: 100 - limit.used_percentage,
                              reset: limit.resets_at.map(Date.init(timeIntervalSince1970:)))
        }
        guard !rows.isEmpty else { throw ReadError.unavailable }
        return rows
    }

    private struct Codex: Decodable {
        struct Limit: Decodable {
            let usedPercent: Double
            let windowDurationMins: Int?
            let resetsAt: Double?

            func label(_ fallback: String) -> String {
                switch windowDurationMins {
                case 10080: return "Weekly"
                case 1440: return "Daily"
                case 60: return "1 hour"
                case let n? where n > 0: return n % 60 == 0 ? "\(n / 60) hours" : "\(n) min"
                default: return fallback
                }
            }
        }
        struct Group: Decodable {
            let limitName: String?
            let primary, secondary: Limit?
        }
        struct Result: Decodable {
            let rateLimits: Group?
            let rateLimitsByLimitId: [String: Group]?
        }
        let result: Result
    }

    public static func codex(_ data: Data) throws -> [Window] {
        let result = try JSONDecoder().decode(Codex.self, from: data).result
        var groups = result.rateLimitsByLimitId ?? [:]
        if groups.isEmpty, let original = result.rateLimits { groups["codex"] = original }
        var rows: [Window] = []
        for key in groups.keys.sorted() {
            guard let group = groups[key] else { continue }
            let title = key == "codex" ? "" : group.limitName ?? key
            for (label, limit) in [("Primary", group.primary), ("Secondary", group.secondary)] {
                if let limit {
                    rows.append(try Window(group: title, label: limit.label(label),
                                           percent: 100 - limit.usedPercent,
                                           reset: limit.resetsAt.map(Date.init(timeIntervalSince1970:))))
                }
            }
        }
        guard !rows.isEmpty else { throw ReadError.unavailable }
        return rows
    }

    private struct Google: Decodable {
        struct Bucket: Decodable {
            let window, name, reset_time: String?
            let remaining_fraction, remaining_amount, reset_in_seconds: Double?

            var label: String {
                switch window {
                case "weekly": return "Weekly"
                case "five_hour", "5h", "5_hour": return "5 hours"
                case "daily": return "Daily"
                default: return name ?? window ?? "Quota"
                }
            }
        }
        struct Group: Decodable {
            let name: String
            let buckets: [Bucket]
        }
        struct Payload: Decodable { let groups: [Group] }
        struct Command: Decodable { let data: Payload }
        let status: String?
        let command: Command
    }

    public static func google(_ data: Data, at now: Date) throws -> [Window] {
        let output = try JSONDecoder().decode(Google.self, from: data)
        guard output.status == nil || output.status == "SUCCESS" else { throw ReadError.unavailable }
        let iso = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var rows: [Window] = []
        for group in output.command.data.groups {
            for bucket in group.buckets {
                var reset = bucket.reset_in_seconds.map(now.addingTimeInterval)
                if let text = bucket.reset_time {
                    reset = iso.date(from: text) ?? precise.date(from: text) ?? reset
                    guard reset != nil else { throw ReadError.invalid }
                }
                let percent = bucket.remaining_fraction.map { $0 * 100 }
                rows.append(try Window(group: group.name, label: bucket.label, percent: percent,
                                       count: percent == nil ? bucket.remaining_amount : nil, reset: reset))
            }
        }
        guard !rows.isEmpty else { throw ReadError.unavailable }
        return rows
    }
}
