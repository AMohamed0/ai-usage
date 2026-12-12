import Foundation
import UsageCore

/// Windows reported by one agy status line event, and the keys of windows it marked disabled.
public struct StatusLineQuota: Equatable, Sendable {
    public let rows: [Window]
    public let dropped: Set<String>
}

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
            var groupRows: [Window] = []
            for (label, limit) in [("Primary", group.primary), ("Secondary", group.secondary)] {
                if let limit {
                    groupRows.append(try Window(group: title, label: limit.label(label),
                                                percent: 100 - limit.usedPercent,
                                                reset: limit.resetsAt.map(Date.init(timeIntervalSince1970:))))
                }
            }
            rows.append(contentsOf: sortWindows(groupRows))
        }
        guard !rows.isEmpty else { throw ReadError.unavailable }
        return rows
    }

    private struct Google: Decodable {
        struct Bucket: Decodable {
            let window, name, reset_time: String?
            let disabled: Bool?
            let remaining_fraction, remaining_amount, reset_in_seconds: Double?

            var label: String {
                googleWindowLabel(window, fallback: name ?? window ?? "Quota")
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
        let (iso, precise) = dateFormatters()
        var rows: [Window] = []
        let groups = output.command.data.groups
        guard groups.contains(where: { !$0.buckets.isEmpty }) else { throw ReadError.unavailable }
        for group in groups {
            let name = googleGroupName(group.name)
            for bucket in group.buckets where bucket.disabled != true {
                let reset = try parseReset(time: bucket.reset_time, seconds: bucket.reset_in_seconds,
                                           at: now, iso: iso, precise: precise)
                let percent = bucket.remaining_fraction.map { $0 * 100 }
                rows.append(try Window(group: name, label: bucket.label, percent: percent,
                                       count: percent == nil ? bucket.remaining_amount : nil, reset: reset))
            }
        }
        return arrangeGoogle(rows)
    }

    private struct GoogleStatusLine: Decodable {
        struct Bucket: Decodable {
            let remaining_fraction: Double?
            let remaining_amount: Double?
            let reset_time: String?
            let reset_in_seconds: Double?
            let disabled: Bool?
        }
        let quota: [String: Bucket]
    }

    public static func googleStatusLine(_ data: Data, at now: Date) throws -> StatusLineQuota {
        let output = try JSONDecoder().decode(GoogleStatusLine.self, from: data)
        let (iso, precise) = dateFormatters()
        var rows: [Window] = []
        var dropped: Set<String> = []
        for id in output.quota.keys.sorted() {
            guard let bucket = output.quota[id] else { continue }
            let (group, label) = googleBucketDescriptor(id)
            if bucket.disabled == true {
                dropped.insert(Window.key(group: group, label: label))
                continue
            }
            // A bucket without an amount says nothing new, so any cached window stays.
            guard bucket.remaining_fraction != nil || bucket.remaining_amount != nil else { continue }
            let reset = try parseReset(time: bucket.reset_time, seconds: bucket.reset_in_seconds,
                                       at: now, iso: iso, precise: precise)
            let percent = bucket.remaining_fraction.map { $0 * 100 }
            rows.append(try Window(group: group, label: label, percent: percent,
                                   count: percent == nil ? bucket.remaining_amount : nil, reset: reset))
        }
        guard !rows.isEmpty || !dropped.isEmpty else { throw ReadError.unavailable }
        return StatusLineQuota(rows: arrangeGoogle(rows), dropped: dropped)
    }

    /// Gemini before third-party models, and shorter windows first within a group.
    public static func arrangeGoogle(_ rows: [Window]) -> [Window] {
        var firstSeen: [String: Int] = [:]
        for (index, row) in rows.enumerated() where firstSeen[row.group] == nil { firstSeen[row.group] = index }
        func rank(_ item: (offset: Int, element: Window)) -> (Int, Int, Int, Int) {
            (googleGroupOrder(item.element.group), firstSeen[item.element.group] ?? 0,
             windowOrder(item.element.label), item.offset)
        }
        return rows.enumerated().sorted { rank($0) < rank($1) }.map(\.element)
    }

    private static func dateFormatters() -> (ISO8601DateFormatter, ISO8601DateFormatter) {
        let iso = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (iso, precise)
    }

    private static func parseReset(time: String?, seconds: Double?, at now: Date,
                                   iso: ISO8601DateFormatter, precise: ISO8601DateFormatter) throws -> Date? {
        if let seconds, !seconds.isFinite { throw ReadError.invalid }
        var reset = seconds.map(now.addingTimeInterval)
        if let text = time, !text.isEmpty {
            reset = iso.date(from: text) ?? precise.date(from: text) ?? reset
            guard reset != nil else { throw ReadError.invalid }
        }
        return reset
    }

    private static func googleWindowLabel(_ window: String?, fallback: String) -> String {
        switch window?.lowercased() {
        case "weekly": return "Weekly"
        case "five_hour", "5h", "5_hour": return "5 hours"
        case "daily": return "Daily"
        default: return fallback
        }
    }

    private static func googleGroupName(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "gemini" || lower == "gemini models" { return "Gemini Models" }
        if lower == "3p" || lower == "3p models"
            || lower.contains("third-party") || lower.contains("third party")
            || (lower.contains("claude") && lower.contains("gpt")) {
            return "Claude & GPT via Google"
        }
        return raw
    }

    private static func googleBucketDescriptor(_ id: String) -> (group: String, label: String) {
        let lower = id.lowercased()
        let parts = lower.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return ("", googleWindowLabel(lower, fallback: id)) }
        let group: String
        switch parts[0] {
        case "gemini": group = "Gemini Models"
        case "3p": group = "Claude & GPT via Google"
        default: group = parts[0]
        }
        return (group, googleWindowLabel(parts[1], fallback: parts[1]))
    }

    private static func googleGroupOrder(_ group: String) -> Int {
        switch group {
        case "Gemini Models": return 0
        case "Claude & GPT via Google": return 1
        default: return 2
        }
    }

    private static func windowOrder(_ label: String) -> Int {
        switch label {
        case "1 hour": return 0
        case "5 hours": return 1
        case "Daily": return 2
        case "Weekly": return 3
        default: return 4
        }
    }

    private static func sortWindows(_ rows: [Window]) -> [Window] {
        rows.enumerated().sorted { lhs, rhs in
            let left = windowOrder(lhs.element.label)
            let right = windowOrder(rhs.element.label)
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }
}
