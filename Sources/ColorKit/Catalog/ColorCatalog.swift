// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Concrete colours by DTCG token path, in document order.
///
/// The bundled catalogue is the foundation colour set of the platform:
/// 149 CSS named colours under `color.named.*` and 15 ramps of eleven steps
/// plus a `base` alias under `color.ramp.*` (329 paths). It is read from one
/// DTCG 2025.10 resource; ``dtcgData()`` writes the same model back, and for
/// the bundled catalogue the result is byte-identical to
/// ``bundledDTCGData()``. ColorKit lookups and the DTCG projection therefore
/// share one source.
///
/// ```swift
/// let catalog = try ColorCatalog.bundled()
/// try catalog.value("color.ramp.slate.950").srgb   // exact authored sRGB with alpha
/// try catalog.color("color.named.rebeccapurple")   // ColorKit colour
/// let bytes = try ColorCatalog.bundledDTCGData()   // hand to a DTCG resolver
/// ```
///
/// Semantic roles (`color.semantic.*`), modes and themes are not part of this
/// catalogue; they belong to the style layer that references these paths.
public struct ColorCatalog: Sendable {
    /// One token.
    public struct Entry: Hashable, Sendable {
        public let path: String
        public let value: Value
        /// The token's `$description`, if any.
        public let description: String?
    }

    public enum Value: Hashable, Sendable {
        case literal(ColorValue)
        /// A DTCG alias such as `{color.ramp.blue.500}`; stores the target path.
        case alias(String)
    }

    /// One ramp: its hue and step names in document order (for example `50` … `950`, `base`).
    public struct Ramp: Hashable, Sendable {
        public let hue: String
        public let steps: [String]
    }

    /// Every token in document order.
    public let entries: [Entry]
    private let index: [String: Int]
    /// The optional DTCG `hex` fallback per path, kept for the projection.
    private let hexFallbacks: [String: String]

    public var paths: [String] { entries.map(\.path) }
    public var count: Int { entries.count }

    /// Names under `color.named`, in document order.
    public var namedColorNames: [String] {
        entries.compactMap { e in
            let parts = e.path.split(separator: ".")
            return parts.count == 3 && parts[0] == "color" && parts[1] == "named" ? String(parts[2]) : nil
        }
    }

    /// Ramps under `color.ramp`, in document order.
    public var ramps: [Ramp] {
        var order: [String] = []
        var steps: [String: [String]] = [:]
        for e in entries {
            let parts = e.path.split(separator: ".").map(String.init)
            guard parts.count == 4, parts[0] == "color", parts[1] == "ramp" else { continue }
            if steps[parts[2]] == nil { order.append(parts[2]) }
            steps[parts[2], default: []].append(parts[3])
        }
        return order.map { Ramp(hue: $0, steps: steps[$0]!) }
    }

    public func entry(_ path: String) -> Entry? { index[path].map { entries[$0] } }

    public func contains(_ path: String) -> Bool { index[path] != nil }

    /// The value at `path`, following aliases.
    public func value(_ path: String) throws(ColorCatalogError) -> ColorValue {
        var current = path
        var seen: [String] = []
        while true {
            guard let e = entry(current) else {
                throw seen.isEmpty ? .unknownPath(path) : .missingAliasTarget(path: seen.last!, target: current)
            }
            switch e.value {
            case .literal(let v): return v
            case .alias(let target):
                seen.append(current)
                guard !seen.contains(target) else { throw .aliasCycle(path: path) }
                current = target
            }
        }
    }

    /// The colorimetric colour at `path` (alpha dropped).
    public func color(_ path: String) throws(ColorCatalogError) -> Color { try value(path).color }

    /// `color.named.<name>`; the name is matched in lower case, as in CSS.
    public func named(_ name: String) throws(ColorCatalogError) -> ColorValue {
        try value("color.named." + name.lowercased())
    }

    /// `color.ramp.<hue>.<step>`.
    public func ramp(_ hue: String, step: String) throws(ColorCatalogError) -> ColorValue {
        try value("color.ramp.\(hue).\(step)")
    }

    // MARK: Reading

    /// Reads a DTCG 2025.10 colour document: groups of `color` tokens with literal
    /// `{colorSpace, components, alpha[, hex]}` values or `{path}` aliases to other tokens in the
    /// same document. Anything else is rejected with the path and the reason.
    ///
    /// - Parameter groups: Only read tokens under these paths (for example `["color.named",
    ///   "color.ramp"]` from a file that also holds dimensions or semantic aliases); everything
    ///   else is skipped unread. `nil` reads the whole document.
    public init(dtcg data: Data, groups: [String]? = nil) throws(ColorCatalogError) {
        let document: JSONDocument
        do { document = try JSONDocument(parsing: data) } catch {
            switch error {
            case .malformed(let offset, let reason): throw .malformedJSON(offset: offset, reason: reason)
            case .duplicateKey(let path): throw .duplicateKey(path: path)
            }
        }
        guard let root = document.members else { throw .invalidStructure(path: "", reason: "the root must be an object") }
        var entries: [Entry] = []
        var hex: [String: String] = [:]
        func walk(_ members: [JSONDocument.Member], prefix: String) throws(ColorCatalogError) {
            for m in members {
                let path = prefix.isEmpty ? m.key : prefix + "." + m.key
                if let groups, !groups.contains(where: { path == $0 || path.hasPrefix($0 + ".") || $0.hasPrefix(path + ".") }) {
                    continue
                }
                guard !m.key.hasPrefix("$") else {
                    throw .invalidStructure(path: path, reason: "group properties are not supported; put them on tokens")
                }
                guard !m.key.isEmpty, !m.key.contains("."), !m.key.contains("{"), !m.key.contains("}") else {
                    throw .invalidStructure(path: path, reason: "a name must be non-empty without '.', '{' or '}'")
                }
                guard let fields = m.value.members else {
                    throw .invalidStructure(path: path, reason: "expected a token or a group")
                }
                guard fields.contains(where: { $0.key == "$value" }) else {
                    try walk(fields, prefix: path)
                    continue
                }
                let extra = Set(fields.map(\.key)).subtracting(["$type", "$value", "$description"])
                guard extra.isEmpty else {
                    throw .invalidStructure(path: path, reason: "unsupported token members \(extra.sorted())")
                }
                guard m.value["$type"]?.stringValue == "color" else {
                    throw .invalidStructure(path: path, reason: "$type must be \"color\"")
                }
                let description = m.value["$description"]?.stringValue
                let raw = m.value["$value"]!
                if let text = raw.stringValue {
                    guard text.count > 2, text.first == "{", text.last == "}",
                          !text.dropFirst().dropLast().contains(where: { $0 == "{" || $0 == "}" }) else {
                        throw .invalidStructure(path: path, reason: "a string value must be an alias {path}")
                    }
                    entries.append(Entry(path: path, value: .alias(String(text.dropFirst().dropLast())),
                                         description: description))
                    continue
                }
                let (value, fallback) = try Self.literal(raw, path: path)
                if let fallback { hex[path] = fallback }
                entries.append(Entry(path: path, value: .literal(value), description: description))
            }
        }
        try walk(root, prefix: "")
        try self.init(entries: entries, hexFallbacks: hex)
    }

    /// A catalogue from entries; aliases must resolve inside it.
    public init(entries: [Entry]) throws(ColorCatalogError) {
        try self.init(entries: entries, hexFallbacks: [:])
    }

    private init(entries: [Entry], hexFallbacks: [String: String]) throws(ColorCatalogError) {
        var index: [String: Int] = [:]
        for (i, e) in entries.enumerated() {
            guard index.updateValue(i, forKey: e.path) == nil else { throw .duplicateKey(path: e.path) }
        }
        // A path may not be both a token and a group.
        for e in entries {
            var parts = e.path.split(separator: ".").dropLast()
            while !parts.isEmpty {
                let prefix = parts.joined(separator: ".")
                if index[prefix] != nil { throw .invalidStructure(path: e.path, reason: "\(prefix) is a token, not a group") }
                parts = parts.dropLast()
            }
        }
        self.entries = entries; self.index = index; self.hexFallbacks = hexFallbacks
        for e in entries { _ = try value(e.path) }
    }

    package static func literal(_ raw: JSONDocument, path: String) throws(ColorCatalogError) -> (ColorValue, String?) {
        guard let fields = raw.members else {
            throw .invalidStructure(path: path, reason: "$value must be an object or an alias")
        }
        let extra = Set(fields.map(\.key)).subtracting(["colorSpace", "components", "alpha", "hex"])
        guard extra.isEmpty else { throw .invalidComponents(path: path, reason: "unknown members \(extra.sorted())") }
        guard let name = raw["colorSpace"]?.stringValue else {
            throw .invalidComponents(path: path, reason: "colorSpace missing")
        }
        guard let space = ColorSpace(dtcgName: name) else {
            throw .invalidComponents(path: path, reason: "colorSpace \"\(name)\" is not supported")
        }
        guard let list = raw["components"]?.elements else {
            throw .invalidComponents(path: path, reason: "components must be an array of three numbers")
        }
        var components: [Double] = []
        for c in list {
            guard let d = c.doubleValue else {
                throw .invalidComponents(path: path, reason: c.stringValue == "none"
                    ? "the \"none\" keyword is not supported" : "components must be numbers")
            }
            components.append(d)
        }
        let alpha: Double
        if let a = raw["alpha"] {
            guard let d = a.doubleValue else { throw .invalidComponents(path: path, reason: "alpha must be a number") }
            alpha = d
        } else { alpha = 1 }
        let hex = raw["hex"]
        if let hex, hex.stringValue == nil { throw .invalidComponents(path: path, reason: "hex must be a string") }
        do {
            return (try ColorValue(space, components: components, alpha: alpha), hex?.stringValue)
        } catch {
            let reason: String
            switch error {
            case .componentCount(let n): reason = "expected 3 components, found \(n)"
            case .notFinite: reason = "components and alpha must be finite"
            case .alphaOutOfRange(let a): reason = "alpha \(a) is outside 0…1"
            case .componentOutOfRange(let i, let v): reason = "component \(i) = \(v) is outside 0…1 for \(name)"
            }
            throw .invalidComponents(path: path, reason: reason)
        }
    }

    // MARK: Projection

    /// The catalogue as a DTCG 2025.10 token document: groups in document order, each token with
    /// `$type` and `$value` (`colorSpace`, `components`, `alpha`), aliases as `{path}`. Written in
    /// the canonical form of the bundled resource (two-space indent, final newline).
    public func dtcgData() -> Data { dtcgDocument().canonicalData() }

    package func dtcgDocument() -> JSONDocument {
        final class Node {
            var children: [(String, Node)] = []
            var token: JSONDocument?
            func child(_ key: String) -> Node {
                if let n = children.first(where: { $0.0 == key }) { return n.1 }
                let n = Node(); children.append((key, n)); return n
            }
            func document() -> JSONDocument {
                token ?? .object(children.map { .init($0.0, $0.1.document()) })
            }
        }
        let root = Node()
        for e in entries {
            var node = root
            for part in e.path.split(separator: ".") { node = node.child(String(part)) }
            var members: [JSONDocument.Member] = [.init("$type", .string("color"))]
            if let d = e.description { members.append(.init("$description", .string(d))) }
            switch e.value {
            case .alias(let target): members.append(.init("$value", .string("{\(target)}")))
            case .literal(let v):
                var value: [JSONDocument.Member] = [
                    .init("colorSpace", .string(v.colorSpace.rawValue)),
                    .init("components", .array(v.components.map(JSONDocument.number))),
                    .init("alpha", JSONDocument.number(v.alpha)),
                ]
                if let hex = hexFallbacks[e.path] { value.append(.init("hex", .string(hex))) }
                members.append(.init("$value", .object(value)))
            }
            node.token = .object(members)
        }
        return root.document()
    }

    // MARK: Comparison

    /// One difference between two catalogues.
    public enum Difference: Hashable, Sendable, CustomStringConvertible {
        case missing(String)
        case unexpected(String)
        case changed(path: String, expected: Value, found: Value)
        /// Same paths, different document order; gives the first position that differs.
        case reordered(position: Int, expected: String, found: String)

        public var description: String {
            switch self {
            case .missing(let p): "missing \(p)"
            case .unexpected(let p): "unexpected \(p)"
            case .changed(let p, let e, let f): "\(p): expected \(e), found \(f)"
            case .reordered(let i, let e, let f): "order differs at \(i): expected \(e), found \(f)"
            }
        }
    }

    /// Every path that is missing, unexpected or different from `reference`, compared exactly
    /// (colour space, every component bit, alpha, alias target), then the document order.
    public func differences(from reference: ColorCatalog) -> [Difference] {
        var out: [Difference] = []
        for e in reference.entries {
            guard let mine = entry(e.path) else { out.append(.missing(e.path)); continue }
            if mine.value != e.value { out.append(.changed(path: e.path, expected: e.value, found: mine.value)) }
        }
        for e in entries where !reference.contains(e.path) { out.append(.unexpected(e.path)) }
        if out.isEmpty, let i = zip(paths, reference.paths).enumerated().first(where: { $0.element.0 != $0.element.1 }) {
            out.append(.reordered(position: i.offset, expected: i.element.1, found: i.element.0))
        }
        return out
    }

    // MARK: Bundled resource

    /// The resource name of the bundled catalogue.
    public static let bundledResourceName = "foundation-colors.tokens"

    /// The bundled DTCG resource exactly as shipped (UTF-8 JSON, root `color` with groups
    /// `named` and `ramp`). Works offline.
    public static func bundledDTCGData() throws(ColorCatalogError) -> Data {
        try CatalogResource.data(bundledResourceName)
    }

    /// The bundled foundation catalogue (329 paths).
    public static func bundled() throws(ColorCatalogError) -> ColorCatalog {
        try ColorCatalog(dtcg: bundledDTCGData())
    }
}

/// A diagnostic from reading or validating a colour catalogue. Every case names the token path.
public enum ColorCatalogError: Error, Hashable, Sendable, CustomStringConvertible {
    case missingResource(String)
    case malformedJSON(offset: Int, reason: String)
    /// The same key twice in one object, or the same path twice.
    case duplicateKey(path: String)
    case invalidStructure(path: String, reason: String)
    case invalidComponents(path: String, reason: String)
    case unknownPath(String)
    case missingAliasTarget(path: String, target: String)
    case aliasCycle(path: String)

    public var description: String {
        switch self {
        case .missingResource(let n): "resource \(n) is missing from the bundle"
        case .malformedJSON(let o, let r): "malformed JSON at byte \(o): \(r)"
        case .duplicateKey(let p): "\(p): duplicate key; every path must be unique"
        case .invalidStructure(let p, let r): "\(p): \(r)"
        case .invalidComponents(let p, let r): "\(p): \(r)"
        case .unknownPath(let p): "\(p): no such colour"
        case .missingAliasTarget(let p, let t): "\(p): alias target \(t) does not exist"
        case .aliasCycle(let p): "\(p): alias cycle"
        }
    }
}

enum CatalogResource {
    static func data(_ name: String) throws(ColorCatalogError) -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Catalog") else {
            throw .missingResource(name)
        }
        do { return try Data(contentsOf: url) } catch { throw .missingResource(name) }
    }
}
