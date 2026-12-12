import Darwin
import Foundation
import UsageCore

/// Run on a background queue. Each read owns a short-lived child process.
public struct Commands {
    private let directories: [String]
    private let timeout: TimeInterval

    public init(directories: [String] = ["/opt/homebrew/bin", "/usr/local/bin",
                                         NSHomeDirectory() + "/.local/bin"], timeout: TimeInterval = 20) {
        self.directories = directories
        self.timeout = timeout
    }

    public func read(_ provider: Provider) throws -> Snapshot {
        guard provider != .claude else { throw ReadError.unavailable }
        let name = provider == .codex ? "codex" : "agy"
        let paths = directories.map { $0 + "/" + name }
        guard let path = paths.first(where: FileManager.default.isExecutableFile) else {
            throw ReadError.missingTool
        }
        let process = Process()
        let output = Pipe()
        let input = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = provider == .codex ? ["app-server"] : ["usage", "--json"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        try process.run()
        let writer = input.fileHandleForWriting
        defer {
            try? writer.close()
            try? output.fileHandleForReading.close()
            if process.isRunning {
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var stream = Stream(fd: output.fileHandleForReading.fileDescriptor, deadline: deadline)
        if provider == .codex {
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            func send(_ request: String) throws {
                try writer.write(contentsOf: Data((request + "\n").utf8))
            }
            try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"clearance","version":"1.0"}}}"#)
            _ = try stream.response(id: 1)
            try send(#"{"method":"initialized"}"#)
            try send(#"{"id":2,"method":"account/rateLimits/read","params":null}"#)
            return Snapshot(rows: try Quotas.codex(stream.response(id: 2)))
        }

        try writer.close()
        while try stream.receive() {}
        while process.isRunning {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReadError.timedOut }
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard process.terminationStatus == 0 else { throw ReadError.unavailable }
        let now = Date()
        return Snapshot(at: now, rows: try Quotas.google(stream.buffer, at: now))
    }
}

private struct Stream {
    let fd: Int32
    let deadline: TimeInterval
    var buffer = Data()

    mutating func receive() throws -> Bool {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { throw ReadError.timedOut }
        var source = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = poll(&source, 1, Int32(ceil(remaining * 1000)))
        if ready == 0 { throw ReadError.timedOut }
        if ready < 0 && errno == EINTR { return true }
        guard ready > 0 else { throw ReadError.unavailable }
        var chunk = [UInt8](repeating: 0, count: 8192)
        let n = Darwin.read(fd, &chunk, chunk.count)
        guard n >= 0 else { throw ReadError.unavailable }
        guard buffer.count + n <= 2_097_152 else { throw ReadError.invalid }
        buffer.append(contentsOf: chunk.prefix(n))
        return n > 0
    }

    mutating func response(id: Int) throws -> Data {
        while true {
            while let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<end])
                buffer.removeSubrange(...end)
                guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      object["id"] as? Int == id else { continue }
                if let error = object["error"] as? [String: Any] {
                    let message = (error["message"] as? String ?? "").lowercased()
                    if ["auth", "login", "sign in"].contains(where: message.contains) {
                        throw ReadError.signIn
                    }
                    throw ReadError.unavailable
                }
                guard object["result"] != nil else { throw ReadError.invalid }
                return line
            }
            guard try receive() else { throw ReadError.unavailable }
        }
    }
}
