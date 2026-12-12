import Darwin
import Foundation

public enum Provider: String, CaseIterable, Sendable {
    case codex, claude, antigravity

    public var name: String {
        switch self {
        case .codex: return "OpenAI Codex"
        case .claude: return "Claude Code"
        case .antigravity: return "Google Antigravity"
        }
    }
}

public enum ReadError: Error, Sendable {
    case invalid, unavailable, missingTool, timedOut, signIn
}

public struct Window: Codable, Equatable, Sendable {
    public let group: String
    public let label: String
    public let percent: Double?
    public let count: Double?
    public let reset: Date?
    public let updatedAt: Date?

    public init(group: String = "", label: String, percent: Double? = nil,
                count: Double? = nil, reset: Date? = nil, updatedAt: Date? = nil) throws {
        guard !label.isEmpty, (percent != nil) != (count != nil),
              (0...100).contains(percent ?? 0), (count ?? 0) >= 0,
              (count ?? 0).isFinite else { throw ReadError.invalid }
        self.group = group
        self.label = label
        self.percent = percent
        self.count = count
        self.reset = reset
        self.updatedAt = updatedAt
    }

    private init(validated group: String, label: String, percent: Double?, count: Double?,
                 reset: Date?, updatedAt: Date?) {
        self.group = group
        self.label = label
        self.percent = percent
        self.count = count
        self.reset = reset
        self.updatedAt = updatedAt
    }

    /// Identifies the same quota window across readings.
    public var key: String { Self.key(group: group, label: label) }
    public static func key(group: String, label: String) -> String { group + "\n" + label }
    public var exhausted: Bool { percent == 0 || count == 0 }
    public var low: Bool { percent.map { $0 <= 20 } ?? (count == 0) }
    public func expired(at now: Date) -> Bool { reset.map { $0 <= now } ?? false }
    public func updated(fallback: Date) -> Date { updatedAt ?? fallback }

    public func stale(at now: Date, fallback: Date) -> Bool {
        let time = updated(fallback: fallback)
        return now.timeIntervalSince(time) > 600 || time > now.addingTimeInterval(60)
    }

    public func withUpdatedAt(_ date: Date?) -> Window {
        Window(validated: group, label: label, percent: percent, count: count, reset: reset, updatedAt: date)
    }
}

public struct Snapshot: Codable, Equatable, Sendable {
    public let at: Date
    public let rows: [Window]

    public init(at: Date = Date(), rows: [Window]) {
        self.at = at
        self.rows = rows
    }

    public func stale(at now: Date) -> Bool { now.timeIntervalSince(at) > 600 || at > now.addingTimeInterval(60) }

    /// Applies a reading that covers only some windows. Windows it omits keep their
    /// values and original capture time, unless their key is in `dropped`.
    /// Returns nil when `incoming` is older than this reading.
    public func mergingPartial(_ incoming: Snapshot, dropping dropped: Set<String> = []) -> Snapshot? {
        guard incoming.at >= at else { return nil }
        let replaced = Set(incoming.rows.map(\.key)).union(dropped)
        let kept = rows.filter { !replaced.contains($0.key) }
            .map { $0.withUpdatedAt($0.updated(fallback: at)) }
        let merged = incoming.rows.map { $0.withUpdatedAt(nil) } + kept
        // An empty snapshot clears the last disabled window and still orders later writes.
        return Snapshot(at: incoming.at, rows: merged)
    }
}

public func countdown(_ interval: TimeInterval) -> String {
    if interval <= 0 { return "Expired" }
    if interval < 60 { return "<1m" }
    let minutes = Int(min(interval / 60, 52560000))
    let hours = minutes / 60
    if hours >= 24 { return "\(hours / 24)d \(hours % 24)h" }
    if hours > 0 { return "\(hours)h \(minutes % 60)m" }
    return "\(minutes)m"
}

public enum Signals {
    public static let codexRefresh = Notification.Name("local.clearance.menubar.codex-refresh")
    public static let claudeUpdated = Notification.Name("local.clearance.menubar.claude-updated")
    public static let antigravityUpdated = Notification.Name("local.clearance.menubar.antigravity-updated")

    public static func post(_ name: Notification.Name) {
        CFNotificationCenterPostNotificationWithOptions(
            CFNotificationCenterGetDistributedCenter(),
            CFNotificationName(name.rawValue as CFString),
            nil,
            nil,
            CFOptionFlags(kCFNotificationDeliverImmediately)
        )
    }
}

public struct Cache {
    private let directory: URL

    public init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,
                                                          in: .userDomainMask)[0].appendingPathComponent("Clearance")) {
        self.directory = directory
    }

    private func url(_ provider: Provider) -> URL {
        directory.appendingPathComponent(provider.rawValue + ".json")
    }

    public func load(_ provider: Provider) -> Snapshot? {
        guard let data = try? Data(contentsOf: url(provider)) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    /// Replaces the cached reading unless it is newer than `value`.
    @discardableResult
    public func save(_ value: Snapshot, for provider: Provider) throws -> Bool {
        try withLock {
            if let existing = current(provider), value.at < existing.at { return false }
            try write(value, for: provider)
            return true
        }
    }

    /// Merges a partial reading into the cached one. `arrange` orders the merged windows.
    @discardableResult
    public func merge(_ value: Snapshot, for provider: Provider, dropping dropped: Set<String> = [],
                      arrange: ([Window]) -> [Window] = { $0 }) throws -> Bool {
        try withLock {
            var next = value
            if let existing = current(provider) {
                guard let merged = existing.mergingPartial(value, dropping: dropped) else { return false }
                next = merged
            }
            try write(Snapshot(at: next.at, rows: arrange(next.rows)), for: provider)
            return true
        }
    }

    /// A reading stamped in the future, after a clock change, must not block newer ones.
    private func current(_ provider: Provider) -> Snapshot? {
        guard let existing = load(provider), existing.at <= Date().addingTimeInterval(60) else { return nil }
        return existing
    }

    private func write(_ value: Snapshot, for provider: Provider) throws {
        try JSONEncoder().encode(value).write(to: url(provider), options: .atomic)
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let lockPath = directory.appendingPathComponent(".lock").path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return try body() }
        defer {
            _ = flock(fd, LOCK_UN)
            close(fd)
        }
        while flock(fd, LOCK_EX) != 0 && errno == EINTR {}
        return try body()
    }
}
