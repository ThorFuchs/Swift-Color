// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The four opaque colour roles of a tile pattern, in catalog order.
public enum TileChannel: Int, CaseIterable, Hashable, Sendable, Codable {
    case background = 0, primary, secondary, tertiary
}

/// One shape of a tile, in the normalized unit cell (0…1, y down).
public enum TilePrimitive: Hashable, Sendable {
    case rectangle(x: Double, y: Double, width: Double, height: Double)
    case circle(centerX: Double, centerY: Double, radius: Double)
    /// An even-odd polygon as captured in the catalog, not a fitted curve.
    case polygon([Double])

    /// Bounding box (minX, minY, maxX, maxY).
    var bounds: (Double, Double, Double, Double) {
        switch self {
        case let .rectangle(x, y, w, h): return (x, y, x + w, y + h)
        case let .circle(cx, cy, r): return (cx - r, cy - r, cx + r, cy + r)
        case let .polygon(v):
            let xs = stride(from: 0, to: v.count, by: 2).map { v[$0] }
            let ys = stride(from: 1, to: v.count, by: 2).map { v[$0] }
            return (xs.min()!, ys.min()!, xs.max()!, ys.max()!)
        }
    }
}

public struct TileOperation: Hashable, Sendable {
    public let channel: TileChannel
    public let primitive: TilePrimitive
}

/// A repeating fill pattern: ordered shapes in a half-open unit cell, painted
/// in up to four opaque channel colours. Later operations paint over earlier
/// ones; the cell repeats by integer translations.
///
/// The 58 patterns are original generated geometry from RHOE-Graphics
/// (catalog `rhoe.tile-catalog.candidate.v2`), carried over byte for byte.
public struct TilePattern: Hashable, Sendable, Identifiable {
    /// Stable id, `TIL-0001` … `TIL-0058`.
    public let id: String
    /// Stable key such as `dots.fine`; usable as `Paint.pattern(id:)`.
    public let key: String
    public let family: String
    public let label: String
    public let tags: [String]
    /// The channels the pattern uses; always starts with `.background`.
    public let channels: [TileChannel]
    /// Suggested preview cell size in points (historical, not a rule).
    public let previewCellPoints: Double
    /// The height of a cell of width 1. Most cells are square; in another ratio than this one, hexagons are not regular.
    public let cellAspect: Double
    public let operations: [TileOperation]
    /// One of the eight patterns proposed for accessible category fills
    /// (still to be checked at final print size).
    public let isAccessibilityCandidate: Bool
}

public enum TileCatalogError: Error, Equatable, Sendable {
    case missingResource(String)
    case invalidResource(String)
    case unknownPattern(String)
    case missingChannel(TileChannel)
}

/// The bundled tile patterns.
public struct TileCatalog: Sendable {
    public let patterns: [TilePattern]

    /// Loads the catalog shipped with the package.
    public static func bundled() throws -> TileCatalog {
        func data(_ name: String) throws -> Data {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Patterns")
            else { throw TileCatalogError.missingResource(name) }
            return try Data(contentsOf: url)
        }
        return try TileCatalog(catalog: data("tile-catalog.rhoe-v2"), index: data("tile-index"))
    }

    init(catalog: Data, index: Data) throws {
        struct RawOperation: Decodable { let kind: String; let channel: Int; let data: [Double] }
        struct RawPattern: Decodable {
            let id, key, label, family: String
            let tags: [String]
            let channels: [String]
            let previewCellPoints: [Double]
            let operations: [RawOperation]
        }
        struct RawCatalog: Decodable { let schema: String; let channels: [String]; let patterns: [RawPattern] }
        struct RawIndex: Decodable {
            struct Entry: Decodable { let id, key, label: String }
            let entries: [Entry]
            let accessibilityCandidateIDs: [String]
        }
        let raw = try JSONDecoder().decode(RawCatalog.self, from: catalog)
        let idx = try JSONDecoder().decode(RawIndex.self, from: index)
        let names = ["background", "primary", "secondary", "tertiary"]
        guard raw.schema == "rhoe.tile-catalog.candidate.v2", raw.channels == names,
              raw.patterns.map(\.id) == idx.entries.map(\.id)
        else { throw TileCatalogError.invalidResource("catalog header") }
        let accessible = Set(idx.accessibilityCandidateIDs)
        patterns = try zip(raw.patterns, idx.entries).map { r, entry in
            let ops = try r.operations.map { op -> TileOperation in
                guard let ch = TileChannel(rawValue: op.channel), op.data.allSatisfy(\.isFinite)
                else { throw TileCatalogError.invalidResource(r.id) }
                let p: TilePrimitive
                switch (op.kind, op.data.count) {
                case ("rect", 4): p = .rectangle(x: op.data[0], y: op.data[1], width: op.data[2], height: op.data[3])
                case ("circle", 3): p = .circle(centerX: op.data[0], centerY: op.data[1], radius: op.data[2])
                case ("polygon", let n) where n >= 6 && n % 2 == 0: p = .polygon(op.data)
                default: throw TileCatalogError.invalidResource(r.id)
                }
                return TileOperation(channel: ch, primitive: p)
            }
            let channels = try r.channels.map { name -> TileChannel in
                guard let i = names.firstIndex(of: name) else { throw TileCatalogError.invalidResource(r.id) }
                return TileChannel(rawValue: i)!
            }
            let size = r.previewCellPoints
            guard size.count == 2, size.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw TileCatalogError.invalidResource(r.id) }
            // The index may carry a clarified display label.
            return TilePattern(id: r.id, key: r.key, family: r.family, label: entry.label, tags: r.tags,
                               channels: channels, previewCellPoints: size[0], cellAspect: size[1] / size[0],
                               operations: ops, isAccessibilityCandidate: accessible.contains(r.id))
        }
    }

    /// The pattern with the given id (`TIL-0001`) or key (`dots.fine`).
    public func pattern(_ idOrKey: String) throws -> TilePattern {
        guard let p = patterns.first(where: { $0.id == idOrKey || $0.key == idOrKey })
        else { throw TileCatalogError.unknownPattern(idOrKey) }
        return p
    }

    public var families: [String] {
        var seen: [String] = []
        for p in patterns where !seen.contains(p.family) { seen.append(p.family) }
        return seen
    }
}
