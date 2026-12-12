import Foundation

func check(_ ok: Bool, file: StaticString = #fileID, line: UInt = #line) {
    if !ok { fatalError("Check failed", file: file, line: line) }
}

func reject(_ ok: Bool, file: StaticString = #fileID, line: UInt = #line) {
    check(!ok, file: file, line: line)
}

func equal<T: Equatable>(_ actual: T, _ expected: T, file: StaticString = #fileID, line: UInt = #line) {
    if actual != expected { fatalError("Expected \(expected), got \(actual)", file: file, line: line) }
}

func expectError<T>(_ operation: @autoclosure () throws -> T, file: StaticString = #fileID, line: UInt = #line) {
    do { _ = try operation() } catch { return }
    fatalError("Expected error", file: file, line: line)
}

let usage = UsageTests()
usage.testCountdown()
try usage.testExpiryAndLow()
try usage.testCache()
try usage.testPartialMergeAndTimestamps()
let parsers = ParserTests()
try parsers.testGoogle()
try parsers.testGoogleStatusLine()
try parsers.testCodex()
try parsers.testClaude()
parsers.testUnavailable()
try testCommands()
print("Passed quota, cache, provider and subprocess checks")
