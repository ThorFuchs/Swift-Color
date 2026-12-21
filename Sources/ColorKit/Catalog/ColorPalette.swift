// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An ordered list of catalogue colours for data and decoration, by token path.
///
/// Members are paths into a ``ColorCatalog`` (`color.ramp.blue.600`), so a
/// palette follows the catalogue and a theme that rebinds those paths.
public struct ColorPalette: Hashable, Sendable, Identifiable {
    public enum Kind: String, Hashable, Sendable, CaseIterable {
        case categorical, sequential, diverging, cyclic, decorative
        /// Categorical colours assigned by a map's adjacency; the algorithm is not part of the palette.
        case qualitativeAdjacency = "qualitative-adjacency"
    }

    /// What a request for more colours than members does.
    public enum Overflow: String, Hashable, Sendable {
        /// Fail; never repeat or invent colours.
        case error
    }

    public let id: String
    public let kind: Kind
    /// Token paths in palette order.
    public let members: [String]
    /// The declared overflow policy, if the source states one. Every palette fails on overflow.
    public let overflow: Overflow?
    /// Diverging palettes: index of the neutral midpoint.
    public let centerIndex: Int?
    /// Sequential palettes: for example `light-to-dark`.
    public let direction: String?
    /// Cyclic palettes: the last member is adjacent to the first.
    public let wrap: Bool?
    /// Decorative palettes: whether the palette may encode quantities by default.
    public let quantitativeDefault: Bool?
    /// Adjacency palettes: who assigns colours to regions (for example `projection-owned`).
    public let adjacencyAlgorithm: String?

    /// The first `count` member paths (all of them when `count` is `nil`).
    ///
    /// Only categorical palettes can be truncated, because only their order is a ranking. Any
    /// other count, and any count above the number of members, is an overflow error.
    public func memberPaths(count: Int? = nil) throws(PaletteError) -> [String] {
        let n = count ?? members.count
        guard n > 0, n <= members.count, count == nil || kind == .categorical || n == members.count else {
            throw .overflow(palette: id, requested: n, available: members.count)
        }
        return Array(members.prefix(n))
    }

    /// The colour values of ``memberPaths(count:)`` in `catalog`.
    public func values(count: Int? = nil, in catalog: ColorCatalog) throws(PaletteError) -> [ColorValue] {
        var out: [ColorValue] = []
        for path in try memberPaths(count: count) {
            do { out.append(try catalog.value(path)) } catch { throw .catalog(error) }
        }
        return out
    }
}

public enum PaletteError: Error, Hashable, Sendable, CustomStringConvertible {
    case missingResource(String)
    case invalidResource(path: String, reason: String)
    case unknownPalette(String)
    case overflow(palette: String, requested: Int, available: Int)
    case catalog(ColorCatalogError)

    public var description: String {
        switch self {
        case .missingResource(let n): "resource \(n) is missing from the bundle"
        case .invalidResource(let p, let r): "\(p): \(r)"
        case .unknownPalette(let id): "no palette \(id)"
        case .overflow(let id, let r, let a):
            "palette \(id): \(r) colours requested, \(a) available; only categorical palettes can be truncated"
        case .catalog(let e): e.description
        }
    }
}

/// The bundled palettes, in source order.
public struct PaletteCatalog: Sendable {
    public let version: Int
    /// Qualification status of the set (`candidate-not-color-vision-qualified` for the bundled one).
    public let status: String
    public let palettes: [ColorPalette]

    public var ids: [String] { palettes.map(\.id) }

    public func palette(_ id: String) throws(PaletteError) -> ColorPalette {
        guard let p = palettes.first(where: { $0.id == id }) else { throw .unknownPalette(id) }
        return p
    }

    /// The ten bundled palettes, validated against the bundled ``ColorCatalog``.
    public static func bundled() throws(PaletteError) -> PaletteCatalog {
        let data: Data, catalog: ColorCatalog
        do {
            data = try CatalogResource.data("palettes")
            catalog = try ColorCatalog.bundled()
        } catch { throw .catalog(error) }
        return try PaletteCatalog(data: data, catalog: catalog)
    }

    /// Reads a palette document; every member must exist in `catalog`.
    public init(data: Data, catalog: ColorCatalog) throws(PaletteError) {
        let doc: JSONDocument
        do { doc = try JSONDocument(parsing: data) } catch {
            switch error {
            case .duplicateKey(let p): throw .invalidResource(path: p, reason: "duplicate key")
            case .malformed(let o, let r): throw .invalidResource(path: "", reason: "malformed JSON at byte \(o): \(r)")
            }
        }
        guard Set(doc.keys) == ["version", "status", "palettes"], let version = doc["version"]?.intValue,
              let status = doc["status"]?.stringValue, let list = doc["palettes"]?.members else {
            throw .invalidResource(path: "", reason: "expected version, status and palettes")
        }
        var palettes: [ColorPalette] = []
        for m in list {
            let p = m.value
            let known: Set<String> = ["kind", "members", "overflow", "centerIndex", "direction", "wrap",
                                      "quantitativeDefault", "adjacencyAlgorithm"]
            let extra = Set(p.keys).subtracting(known)
            guard extra.isEmpty else { throw .invalidResource(path: m.key, reason: "unknown members \(extra.sorted())") }
            guard let kindName = p["kind"]?.stringValue, let kind = ColorPalette.Kind(rawValue: kindName) else {
                throw .invalidResource(path: m.key, reason: "unknown kind")
            }
            guard let raw = p["members"]?.elements, !raw.isEmpty else {
                throw .invalidResource(path: m.key, reason: "members must be a non-empty array")
            }
            var members: [String] = []
            for r in raw {
                guard let path = r.stringValue else { throw .invalidResource(path: m.key, reason: "members are token paths") }
                guard catalog.contains(path) else {
                    throw .invalidResource(path: m.key, reason: "member \(path) is not in the colour catalogue")
                }
                members.append(path)
            }
            var overflow: ColorPalette.Overflow?
            if let o = p["overflow"] {
                guard let v = o.stringValue.flatMap(ColorPalette.Overflow.init) else {
                    throw .invalidResource(path: m.key, reason: "unknown overflow policy")
                }
                overflow = v
            }
            let center = p["centerIndex"]?.intValue
            if p["centerIndex"] != nil {
                guard let center, members.indices.contains(center) else {
                    throw .invalidResource(path: m.key, reason: "centerIndex outside the members")
                }
            }
            palettes.append(ColorPalette(
                id: m.key, kind: kind, members: members, overflow: overflow, centerIndex: center,
                direction: p["direction"]?.stringValue, wrap: p["wrap"]?.boolValue,
                quantitativeDefault: p["quantitativeDefault"]?.boolValue,
                adjacencyAlgorithm: p["adjacencyAlgorithm"]?.stringValue))
        }
        self.version = version; self.status = status; self.palettes = palettes
    }
}
