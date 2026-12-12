import Foundation

/// A JSON document that keeps the order of its keys and the exact text of every string and
/// number, so rewriting a settings file changes only what was meant to change.
indirect enum JSONNode {
    /// The source text of a string, number, `true`, `false` or `null`, and where it was read from.
    case scalar(String, at: Range<Int>?)
    case array([JSONNode])
    case object([(key: String, value: JSONNode)])

    struct Invalid: Error {}

    init(parsing text: String) throws {
        let bytes = Array(text.utf8)
        // Foundation decides what is valid JSON. The parser below only has to find the structure.
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) != nil else { throw Invalid() }
        var parser = Parser(bytes: bytes)
        self = try parser.value()
        parser.skipSpace()
        guard parser.index == bytes.count else { throw Invalid() }
    }

    static func string(_ value: String) -> JSONNode { .scalar(encode(value), at: nil) }

    var string: String? {
        guard case .scalar(let raw, _) = self, raw.hasPrefix("\"") else { return nil }
        return Self.decode(raw)
    }

    var members: [(key: String, value: JSONNode)]? {
        if case .object(let members) = self { return members }
        return nil
    }

    var items: [JSONNode]? {
        if case .array(let items) = self { return items }
        return nil
    }

    /// The value for a key, treating `null` as absent.
    subscript(key: String) -> JSONNode? {
        guard let value = members?.first(where: { $0.key == key })?.value else { return nil }
        if case .scalar("null", _) = value { return nil }
        return value
    }

    /// Replaces the value where the key already is, adds it at the end, or removes it for `nil`.
    func setting(_ key: String, to value: JSONNode?) -> JSONNode {
        guard var members else { return self }
        let index = members.firstIndex { $0.key == key }
        switch (index, value) {
        case (let index?, let value?): members[index].value = value
        case (let index?, nil): members.remove(at: index)
        case (nil, let value?): members.append((key, value))
        case (nil, nil): break
        }
        return .object(members)
    }

    func text(depth: Int = 0) -> String {
        let inner = String(repeating: "  ", count: depth + 1), outer = String(repeating: "  ", count: depth)
        switch self {
        case .scalar(let raw, _):
            return raw
        case .array(let items):
            if items.isEmpty { return "[]" }
            return "[\n" + items.map { inner + $0.text(depth: depth + 1) }.joined(separator: ",\n") + "\n" + outer + "]"
        case .object(let members):
            if members.isEmpty { return "{}" }
            return "{\n" + members.map { inner + Self.encode($0.key) + ": " + $0.value.text(depth: depth + 1) }
                .joined(separator: ",\n") + "\n" + outer + "}"
        }
    }

    static func encode(_ value: String) -> String {
        var text = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": text += "\\\""
            case "\\": text += "\\\\"
            case "\n": text += "\\n"
            case "\r": text += "\\r"
            case "\t": text += "\\t"
            case "\u{08}": text += "\\b"
            case "\u{0C}": text += "\\f"
            case _ where scalar.value < 0x20: text += String(format: "\\u%04x", scalar.value)
            default: text.unicodeScalars.append(scalar)
            }
        }
        return text + "\""
    }

    private static func decode(_ raw: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data("[\(raw)]".utf8)) as? [String])?.first
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0

        mutating func skipSpace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }

        private func peek() throws -> UInt8 {
            guard index < bytes.count else { throw Invalid() }
            return bytes[index]
        }

        private mutating func expect(_ byte: UInt8) throws {
            guard try peek() == byte else { throw Invalid() }
            index += 1
        }

        mutating func value() throws -> JSONNode {
            skipSpace()
            switch try peek() {
            case UInt8(ascii: "{"):
                index += 1
                var members: [(key: String, value: JSONNode)] = []
                skipSpace()
                if try peek() == UInt8(ascii: "}") {
                    index += 1
                    return .object(members)
                }
                while true {
                    skipSpace()
                    guard let key = JSONNode.decode(try string().raw) else { throw Invalid() }
                    skipSpace()
                    try expect(UInt8(ascii: ":"))
                    members.append((key, try value()))
                    skipSpace()
                    if try peek() == UInt8(ascii: ",") {
                        index += 1
                    } else {
                        try expect(UInt8(ascii: "}"))
                        return .object(members)
                    }
                }
            case UInt8(ascii: "["):
                index += 1
                var items: [JSONNode] = []
                skipSpace()
                if try peek() == UInt8(ascii: "]") {
                    index += 1
                    return .array(items)
                }
                while true {
                    items.append(try value())
                    skipSpace()
                    if try peek() == UInt8(ascii: ",") {
                        index += 1
                    } else {
                        try expect(UInt8(ascii: "]"))
                        return .array(items)
                    }
                }
            case UInt8(ascii: "\""):
                let (raw, range) = try string()
                return .scalar(raw, at: range)
            default:
                let start = index
                while index < bytes.count, !Array(",]} \t\n\r".utf8).contains(bytes[index]) { index += 1 }
                guard index > start else { throw Invalid() }
                return .scalar(String(decoding: bytes[start..<index], as: UTF8.self), at: start..<index)
            }
        }

        private mutating func string() throws -> (raw: String, range: Range<Int>) {
            let start = index
            try expect(UInt8(ascii: "\""))
            while try peek() != UInt8(ascii: "\"") {
                index += try peek() == UInt8(ascii: "\\") ? 2 : 1
            }
            index += 1
            return (String(decoding: bytes[start..<index], as: UTF8.self), start..<index)
        }
    }
}
