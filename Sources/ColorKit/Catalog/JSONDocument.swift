// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A JSON value that keeps member order and the literal text of numbers.
///
/// The catalogue resources are read with it so that order, duplicate keys and
/// number precision are visible, and written back with ``canonicalText()`` in
/// the form the resources use (two-space indent, one value per line, final
/// newline). Shared by ColorKit and Paint; not public API.
package indirect enum JSONDocument: Equatable, Sendable {
    case object([Member])
    case array([JSONDocument])
    case string(String)
    /// A number with its literal source text (`1`, `0.941176471`, `1e-05`).
    case number(Double, literal: String)
    case bool(Bool)
    case null

    package struct Member: Equatable, Sendable {
        package let key: String
        package let value: JSONDocument
        package init(_ key: String, _ value: JSONDocument) { self.key = key; self.value = value }
    }

    package enum ParseError: Error, Equatable, Sendable {
        /// Malformed JSON at a UTF-8 byte offset.
        case malformed(offset: Int, reason: String)
        /// An object has the same key twice; `path` is the dotted path of the second one.
        case duplicateKey(path: String)
    }

    /// A number written as it was authored: integral values without a fraction, others in their
    /// shortest round-trip form.
    package static func number(_ value: Double) -> JSONDocument {
        .number(value, literal: formatted(value))
    }

    package static func formatted(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        return "\(value)"
    }

    package var members: [Member]? { if case .object(let m) = self { m } else { nil } }
    package var elements: [JSONDocument]? { if case .array(let a) = self { a } else { nil } }
    package var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    package var doubleValue: Double? { if case .number(let d, _) = self { d } else { nil } }
    package var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    package var intValue: Int? {
        guard case .number(let d, let literal) = self, !literal.contains("."), !literal.contains("e"),
              !literal.contains("E"), let i = Int(exactly: d) else { return nil }
        return i
    }

    package subscript(key: String) -> JSONDocument? {
        members?.first { $0.key == key }?.value
    }

    package var keys: [String] { members?.map(\.key) ?? [] }

    // MARK: Parsing

    package init(parsing data: Data) throws(ParseError) {
        var parser = Parser(bytes: [UInt8](data))
        parser.skipWhitespace()
        let value = try parser.value(path: "")
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else { throw parser.error("trailing content") }
        self = value
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0

        func error(_ reason: String) -> ParseError { .malformed(offset: index, reason: reason) }

        mutating func skipWhitespace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }

        mutating func expect(_ byte: UInt8) throws(ParseError) {
            guard index < bytes.count, bytes[index] == byte else {
                throw error("expected '\(Character(UnicodeScalar(byte)))'")
            }
            index += 1
        }

        mutating func value(path: String) throws(ParseError) -> JSONDocument {
            guard index < bytes.count else { throw error("unexpected end") }
            switch bytes[index] {
            case UInt8(ascii: "{"): return try object(path: path)
            case UInt8(ascii: "["): return try array(path: path)
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try literal("true"); return .bool(true)
            case UInt8(ascii: "f"): try literal("false"); return .bool(false)
            case UInt8(ascii: "n"): try literal("null"); return .null
            default: return try number()
            }
        }

        mutating func literal(_ word: String) throws(ParseError) {
            for byte in word.utf8 { try expect(byte) }
        }

        mutating func object(path: String) throws(ParseError) -> JSONDocument {
            try expect(UInt8(ascii: "{"))
            var members: [Member] = []
            var seen = Set<String>()
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "}") { index += 1; return .object([]) }
            while true {
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw error("expected a key") }
                let key = try string()
                let child = path.isEmpty ? key : path + "." + key
                guard seen.insert(key).inserted else { throw .duplicateKey(path: child) }
                skipWhitespace()
                try expect(UInt8(ascii: ":"))
                skipWhitespace()
                members.append(Member(key, try value(path: child)))
                skipWhitespace()
                guard index < bytes.count else { throw error("unterminated object") }
                if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
                try expect(UInt8(ascii: "}"))
                return .object(members)
            }
        }

        mutating func array(path: String) throws(ParseError) -> JSONDocument {
            try expect(UInt8(ascii: "["))
            var elements: [JSONDocument] = []
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "]") { index += 1; return .array([]) }
            while true {
                skipWhitespace()
                elements.append(try value(path: "\(path)[\(elements.count)]"))
                skipWhitespace()
                guard index < bytes.count else { throw error("unterminated array") }
                if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
                try expect(UInt8(ascii: "]"))
                return .array(elements)
            }
        }

        mutating func string() throws(ParseError) -> String {
            try expect(UInt8(ascii: "\""))
            var out: [UInt8] = []
            while true {
                guard index < bytes.count else { throw error("unterminated string") }
                let byte = bytes[index]
                index += 1
                switch byte {
                case UInt8(ascii: "\""):
                    guard let s = String(validating: out, as: UTF8.self) else { throw error("invalid UTF-8") }
                    return s
                case UInt8(ascii: "\\"):
                    guard index < bytes.count else { throw error("unterminated escape") }
                    let e = bytes[index]
                    index += 1
                    switch e {
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "u"):
                        var scalar = try hex4()
                        if (0xD800..<0xDC00).contains(scalar) {
                            try literal("\\u")
                            let low = try hex4()
                            guard (0xDC00..<0xE000).contains(low) else { throw error("invalid surrogate pair") }
                            scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                        }
                        guard let u = Unicode.Scalar(scalar) else { throw error("invalid escape") }
                        out.append(contentsOf: Array(String(Character(u)).utf8))
                    default: throw error("invalid escape")
                    }
                case 0x00..<0x20: throw error("control character in string")
                default: out.append(byte)
                }
            }
        }

        mutating func hex4() throws(ParseError) -> UInt32 {
            guard index + 4 <= bytes.count,
                  let s = String(validating: bytes[index..<index + 4], as: UTF8.self),
                  let v = UInt32(s, radix: 16) else { throw error("invalid \\u escape") }
            index += 4
            return v
        }

        mutating func number() throws(ParseError) -> JSONDocument {
            let start = index
            func digits() -> Int {
                let s = index
                while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
                return index - s
            }
            if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
            let integer = digits()
            guard integer > 0 else { throw error("invalid value") }
            if integer > 1, bytes[index - integer] == UInt8(ascii: "0") { throw error("leading zero") }
            if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
                index += 1
                guard digits() > 0 else { throw error("invalid fraction") }
            }
            if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
                index += 1
                if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") { index += 1 }
                guard digits() > 0 else { throw error("invalid exponent") }
            }
            let text = String(decoding: bytes[start..<index], as: UTF8.self)
            guard let value = Double(text), value.isFinite else { throw error("number out of range") }
            return .number(value, literal: text)
        }
    }

    // MARK: Writing

    /// The canonical text: two-space indent, `": "` and `","` separators, one member or element
    /// per line, non-ASCII kept, final newline. It is what the catalogue resources use.
    package func canonicalText() -> String {
        var out = ""
        write(into: &out, indent: 0)
        out += "\n"
        return out
    }

    package func canonicalData() -> Data { Data(canonicalText().utf8) }

    private func write(into out: inout String, indent: Int) {
        let pad = String(repeating: "  ", count: indent + 1)
        let close = String(repeating: "  ", count: indent)
        switch self {
        case .object(let members):
            guard !members.isEmpty else { out += "{}"; return }
            out += "{\n"
            for (i, m) in members.enumerated() {
                out += pad
                Self.writeString(m.key, into: &out)
                out += ": "
                m.value.write(into: &out, indent: indent + 1)
                out += i == members.count - 1 ? "\n" : ",\n"
            }
            out += close + "}"
        case .array(let elements):
            guard !elements.isEmpty else { out += "[]"; return }
            out += "[\n"
            for (i, e) in elements.enumerated() {
                out += pad
                e.write(into: &out, indent: indent + 1)
                out += i == elements.count - 1 ? "\n" : ",\n"
            }
            out += close + "]"
        case .string(let s): Self.writeString(s, into: &out)
        case .number(_, let literal): out += literal
        case .bool(let b): out += b ? "true" : "false"
        case .null: out += "null"
        }
    }

    private static func writeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case let c where c.value < 0x20:
                let hex = String(c.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }
}
