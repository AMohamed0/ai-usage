import Foundation

public enum Provider: String, CaseIterable {
    case codex, claude, antigravity

    public var name: String {
        switch self {
        case .codex: return "OpenAI Codex"
        case .claude: return "Claude Code"
        case .antigravity: return "Google Antigravity"
        }
    }
}

public enum ReadError: Error {
    case invalid, unavailable, missingTool, timedOut, signIn
}

public struct Window: Codable, Equatable {
    public let group: String
    public let label: String
    public let percent: Double?
    public let count: Double?
    public let reset: Date?

    public init(group: String = "", label: String, percent: Double? = nil,
                count: Double? = nil, reset: Date? = nil) throws {
        guard !label.isEmpty, (percent != nil) != (count != nil),
              (0...100).contains(percent ?? 0), (count ?? 0) >= 0,
              (count ?? 0).isFinite else { throw ReadError.invalid }
        self.group = group
        self.label = label
        self.percent = percent
        self.count = count
        self.reset = reset
    }

    public var low: Bool { percent.map { $0 <= 20 } ?? (count == 0) }
    public func expired(at now: Date) -> Bool { reset.map { $0 <= now } ?? false }
}

public struct Snapshot: Codable, Equatable {
    public let at: Date
    public let rows: [Window]

    public init(at: Date = Date(), rows: [Window]) {
        self.at = at
        self.rows = rows
    }

    public func stale(at now: Date) -> Bool { now.timeIntervalSince(at) > 600 || at > now.addingTimeInterval(60) }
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

public struct Cache {
    private let directory: URL

    public init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,
                                                          in: .userDomainMask)[0].appendingPathComponent("AI Usage")) {
        self.directory = directory
    }

    private func url(_ provider: Provider) -> URL {
        directory.appendingPathComponent(provider.rawValue + ".json")
    }

    public func load(_ provider: Provider) -> Snapshot? {
        guard let data = try? Data(contentsOf: url(provider)) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    public func save(_ value: Snapshot, for provider: Provider) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: url(provider), options: .atomic)
    }
}
