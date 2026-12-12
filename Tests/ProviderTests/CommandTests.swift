import Foundation
import Providers
import UsageCore

func testCommands() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    func install(_ name: String, _ script: String) throws {
        let file = directory.appendingPathComponent(name)
        try ("#!/bin/sh\nset -eu\n" + script).write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    }
    let commands = Commands(directories: [directory.path], timeout: 2)
    expectError(try commands.read(.codex))
    try install("codex", """
    test "$1" = app-server
    read -r init
    case "$init" in *initialize*) ;; *) exit 1;; esac
    echo '{"id":1,"result":{}}'
    read -r ready
    read -r request
    case "$request" in *account/rateLimits/read*) ;; *) exit 1;; esac
    echo '{"method":"other"}'
    echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":7}}}}'
    read -r rest || :
    """)
    equal(try commands.read(.codex).rows.first?.percent, 93)
    try install("codex", """
    read -r init
    echo '{"id":1,"result":{}}'
    read -r ready
    read -r request
    echo '{"id":2,"error":{"message":"Login required"}}'
    """)
    do {
        _ = try commands.read(.codex)
        fatalError("Expected authentication failure")
    } catch ReadError.signIn {}
    try install("agy", """
    test "$*" = "usage --json"
    echo '{"command":{"data":{"groups":[{"name":"Example","buckets":[{"remaining_fraction":0.55}]}]}}}'
    """)
    equal(try commands.read(.antigravity).rows.count, 1)
    try install("agy", "exit 1")
    expectError(try commands.read(.antigravity))
    try install("agy", "exec /bin/sleep 8")
    let fast = Commands(directories: [directory.path], timeout: 0.2)
    do {
        _ = try fast.read(.antigravity)
        fatalError("Expected timeout")
    } catch ReadError.timedOut {}
}
