// SPDX-License-Identifier: Apache-2.0
import Foundation

public enum DesignError: Error, Equatable, Sendable {
    case missingResource(String), unknownToken(String), invalidToken(String)
    case typeMismatch(String), aliasCycle(String), unknownFont(String)
    case unknownPalette(String), paletteOverflow(String), invalidDerivation
}

public struct SRGBColor: Codable, Equatable, Sendable {
    public let colorSpace: String
    public let components: [Double]
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) throws {
        guard [red, green, blue, alpha].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw DesignError.invalidToken("sRGB")
        }
        self.colorSpace = "srgb"
        self.components = [red, green, blue]
        self.alpha = alpha
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = try c.decode([Double].self, forKey: .components)
        guard try c.decode(String.self, forKey: .colorSpace) == "srgb", v.count == 3 else {
            throw DesignError.invalidToken("sRGB")
        }
        try self.init(red: v[0], green: v[1], blue: v[2], alpha: c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1)
    }

    public var hexRGB: String {
        "#" + components.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
}

public struct DesignDimension: Codable, Equatable, Sendable {
    public let value: Double
    public let unit: String
}

public struct DesignTypography: Equatable, Sendable {
    public let fontFamily: String
    public let fontSize: DesignDimension
    public let fontWeight: Int
    public let letterSpacing: DesignDimension
    public let lineHeight: Double
}

public struct FontCandidate: Codable, Equatable, Sendable {
    public let id: String
    public let alias: String
    public let family: String
    public let tier: String
    public let admission: String
}

public struct Palette: Codable, Equatable, Sendable {
    public let kind: String
    public let members: [String]
    public let centerIndex: Int?
    public let direction: String?
    public let wrap: Bool?
}

/// R0 reads the trusted bundled catalog. It is not a general DTCG importer,
/// resolver module implementation, or font loader. All font entries are candidates.
public struct DesignCatalog: Sendable {
    private enum Value: Decodable, Sendable {
        case string(String), number(Double), object([String: Value]), array([Value]), boolean(Bool), null
        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let x = try? c.decode(Bool.self) { self = .boolean(x) }
            else if let x = try? c.decode(Double.self) { self = .number(x) }
            else if let x = try? c.decode(String.self) { self = .string(x) }
            else if let x = try? c.decode([String: Value].self) { self = .object(x) }
            else { self = .array(try c.decode([Value].self)) }
        }
        var object: [String: Value]? { if case .object(let x) = self { x } else { nil } }
        var string: String? { if case .string(let x) = self { x } else { nil } }
        var number: Double? { if case .number(let x) = self { x } else { nil } }
    }
    private struct FontManifest: Decodable, Sendable {
        let families: [FontCandidate]
        let defaultRoles: [String: String]
    }
    private struct PaletteManifest: Decodable, Sendable { let palettes: [String: Palette] }
    private let tokens: [String: Value]
    private let fonts: FontManifest
    private let palettes: [String: Palette]

    public static func bundled() throws -> Self {
        return try Self(tokenData: CatalogResources.data("foundation.tokens"), fontData: CatalogResources.data("fonts"), paletteData: CatalogResources.data("palettes"))
    }

    // Internal seam for bounded test fixtures only; no untrusted import contract.
    init(tokenData: Data, fontData: Data, paletteData: Data) throws {
        let decoder = JSONDecoder()
        let root = try decoder.decode([String: Value].self, from: tokenData)
        var flat: [String: Value] = [:]
        func flatten(_ group: [String: Value], _ prefix: String) throws {
            for (key, node) in group {
                guard let object = node.object, !key.isEmpty, !key.contains("."), !key.hasPrefix("$") else {
                    throw DesignError.invalidToken(prefix + key)
                }
                let path = prefix + key
                if object["$value"] != nil { flat[path] = node }
                else { try flatten(object, path + ".") }
            }
        }
        try flatten(root, "")
        tokens = flat
        fonts = try decoder.decode(FontManifest.self, from: fontData)
        palettes = try decoder.decode(PaletteManifest.self, from: paletteData).palettes
        guard Set(fonts.families.map(\.alias)).count == fonts.families.count,
              Set(fonts.families.map(\.family)).count == fonts.families.count else {
            throw DesignError.invalidToken("font registry")
        }
    }

    public var tokenCount: Int { tokens.count }
    public var fontCandidates: [FontCandidate] { fonts.families }
    public var paletteIDs: [String] { palettes.keys.sorted() }

    private func resolved(_ path: String, as type: String, stack: Set<String> = []) throws -> Value {
        guard !stack.contains(path) else { throw DesignError.aliasCycle(path) }
        guard let token = tokens[path]?.object, let value = token["$value"] else { throw DesignError.unknownToken(path) }
        guard token["$type"]?.string == type else { throw DesignError.typeMismatch(path) }
        if let s = value.string, s.hasPrefix("{"), s.hasSuffix("}") {
            return try resolved(String(s.dropFirst().dropLast()), as: type, stack: stack.union([path]))
        }
        return value
    }

    private func component(_ value: Value?, as type: String, path: String) throws -> Value {
        guard let value else { throw DesignError.invalidToken(path) }
        if let s = value.string, s.hasPrefix("{"), s.hasSuffix("}") {
            return try resolved(String(s.dropFirst().dropLast()), as: type)
        }
        return value
    }

    private func dimensionValue(_ value: Value, path: String) throws -> DesignDimension {
        guard let d = value.object, let n = d["value"]?.number, n.isFinite, n >= 0,
              d["unit"]?.string == "px" else { throw DesignError.invalidToken(path) }
        return DesignDimension(value: n, unit: "px")
    }

    public func color(_ path: String) throws -> SRGBColor {
        guard let c = try resolved(path, as: "color").object, c["colorSpace"]?.string == "srgb",
              case .array(let raw)? = c["components"], raw.count == 3 else { throw DesignError.invalidToken(path) }
        let v = raw.compactMap(\.number)
        guard v.count == 3 else { throw DesignError.invalidToken(path) }
        let alpha: Double
        if let a = c["alpha"] { guard let n = a.number else { throw DesignError.invalidToken(path) }; alpha = n }
        else { alpha = 1 }
        return try SRGBColor(red: v[0], green: v[1], blue: v[2], alpha: alpha)
    }

    public func namedColor(_ name: String) throws -> SRGBColor {
        try color("color.named." + name.lowercased())
    }

    public func dimension(_ path: String) throws -> DesignDimension {
        try dimensionValue(resolved(path, as: "dimension"), path: path)
    }

    public func typography(_ path: String) throws -> DesignTypography {
        guard let v = try resolved(path, as: "typography").object,
              let family = try component(v["fontFamily"], as: "fontFamily", path: path).string,
              let weight = try component(v["fontWeight"], as: "fontWeight", path: path).number,
              weight.isFinite, (1...1000).contains(weight), weight.rounded() == weight,
              let leading = try component(v["lineHeight"], as: "number", path: path).number,
              leading.isFinite, leading > 0 else { throw DesignError.invalidToken(path) }
        let size = try dimensionValue(component(v["fontSize"], as: "dimension", path: path), path: path)
        let tracking = try dimensionValue(component(v["letterSpacing"], as: "dimension", path: path), path: path)
        return DesignTypography(fontFamily: family, fontSize: size, fontWeight: Int(weight), letterSpacing: tracking, lineHeight: leading)
    }

    public func palette(_ id: String, count: Int? = nil) throws -> [SRGBColor] {
        guard let p = palettes[id] else { throw DesignError.unknownPalette(id) }
        let n = count ?? p.members.count
        // Truncation only has defined semantics for an ordered categorical palette.
        guard n > 0, n <= p.members.count, count == nil || p.kind == "categorical" || n == p.members.count else {
            throw DesignError.paletteOverflow(id)
        }
        return try p.members.prefix(n).map { try color($0) }
    }

    /// Metadata lookup only: a match does not assert availability of font bytes.
    public func font(alias: String) throws -> FontCandidate {
        guard let f = fonts.families.first(where: { $0.alias == alias }) else { throw DesignError.unknownFont(alias) }
        return f
    }
    public func font(family: String) throws -> FontCandidate {
        guard let f = fonts.families.first(where: { $0.family == family }) else { throw DesignError.unknownFont(family) }
        return f
    }
    public func font(role: String) throws -> FontCandidate {
        guard let a = fonts.defaultRoles[role] else { throw DesignError.unknownFont(role) }
        return try font(alias: a)
    }
}


extension DesignCatalog {
    public var namedColorNames: [String] {
        tokens.keys.filter { $0.hasPrefix("color.named.") }
            .map { String($0.dropFirst("color.named.".count)) }.sorted()
    }
    public var rampFamilies: [String] {
        tokens.keys.filter { $0.hasPrefix("color.ramp.") && $0.hasSuffix(".base") }
            .map { String($0.dropFirst("color.ramp.".count).dropLast(".base".count)) }.sorted()
    }
}
