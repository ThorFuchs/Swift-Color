// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Trusted GD-R1 resources, resolved into platform-neutral values. Does not
/// implement a general DTCG importer, mesh interpolator or rendering backend.
public struct PaintCatalog: Sendable {
    private let design: DesignCatalog
    private let tiles: [TilePreset]
    private let gradients: [String: GradientPreset]
    private let meshes: [String: MeshPreset]
    private let styles: [DrawingStyleID: DrawingStyle]

    public static func bundled() throws -> Self {
        return try Self(design: DesignCatalog.bundled(), tileData: CatalogResources.data("tile-catalog.rhoe-v2"),
                        indexData: CatalogResources.data("tile-index"), gradientData: CatalogResources.data("gradients.tokens"),
                        presetData: CatalogResources.data("paint-presets"))
    }

    // Internal seam for bounded adversarial fixtures, not a general import API.
    init(design: DesignCatalog, tileData: Data, indexData: Data,
         gradientData: Data, presetData: Data) throws {
        self.design = design
        let decoder = JSONDecoder()
        let rawTiles = try decoder.decode(RawTiles.self, from: tileData)
        let index = try decoder.decode(RawIndex.self, from: indexData)
        let document = try decoder.decode([String: [String: RawGradient]].self, from: gradientData)
        let manifest = try decoder.decode(RawManifest.self, from: presetData)
        let channels = ["background", "primary", "secondary", "tertiary"]
        guard rawTiles.schema == "rhoe.tile-catalog.candidate.v2", rawTiles.status == "candidate",
              index.version == 1, index.status == "candidate",
              index.source == "tile-catalog.rhoe-v2.json", rawTiles.channels == channels,
              index.channels == channels, rawTiles.patterns.count == 58, index.entries.count == 58,
              manifest.version == 1, manifest.status == "candidate",
              manifest.gradientTokenDocument == "gradients.tokens.json",
              Set(index.accessibilityCandidateIDs).count == 8,
              Set(index.accessibilityCandidateIDs).isSubset(of: Set(rawTiles.patterns.map(\.id)))
        else { throw PaintError.invalidResource("catalog header") }
        var ts: [TilePreset] = []
        var ids = Set<String>(), keys = Set<String>()
        for (i, pair) in zip(rawTiles.patterns, index.entries).enumerated() {
            let (r, e) = pair
            let expected = "TIL-" + String(repeating: "0", count: 4 - String(i + 1).count) + String(i + 1)
            guard r.id == expected, r.id == e.id, r.key == e.key, r.family == e.family,
                  !r.key.isEmpty, !e.label.isEmpty, ["expanded","backbone","ornamental_focus"].contains(e.tier),
                  ids.insert(r.id).inserted, keys.insert(r.key).inserted,
                  (1...64).contains(r.operations.count)
            else { throw PaintError.invalidResource("tile index " + r.id) }
            let size = try Self.size(r.previewCellPoints, path: r.id)
            guard size.width > 0, size.height > 0 else { throw PaintError.invalidResource(r.id) }
            let ops = try r.operations.map { try Self.operation($0, id: r.id) }
            ts.append(TilePreset(id: r.id, key: r.key, family: r.family, label: e.label, tier: e.tier,
                                 previewCellPoints: size, operations: ops,
                                 accessibilityCandidate: index.accessibilityCandidateIDs.contains(r.id)))
        }
        guard Set(ts.map(\.family)).count == 14 else { throw PaintError.invalidResource("tile families") }
        tiles = ts

        guard Set(document.keys) == ["gradient"], let tokens = document["gradient"],
              tokens.count == 12, Set(tokens.keys) == Set(manifest.gradientPresets.keys)
        else { throw PaintError.invalidResource("gradient inventory") }
        var gs: [String: GradientPreset] = [:]
        for id in tokens.keys.sorted() {
            guard let token = tokens[id], let binding = manifest.gradientPresets[id],
                  token.type == "gradient", binding.stops == "gradient." + id,
                  binding.usage == "decorative",
                  let spread = GradientSpread(rawValue: binding.spread),
                  let interpolation = GradientInterpolation(rawValue: binding.interpolation),
                  token.value.count >= 2, token.value.first?.position == 0,
                  token.value.last?.position == 1
            else { throw PaintError.invalidResource("gradient " + id) }
            var prev = -1.0
            let stops = try token.value.map { s -> PaintGradientStop in
                guard Self.unit(s.position), s.position >= prev else {
                    throw PaintError.invalidResource("gradient stop " + id)
                }
                prev = s.position
                return PaintGradientStop(position: s.position, color: s.color)
            }
            let g = binding.geometry
            let geometry: GradientGeometry
            switch binding.kind {
            case "linear":
                let a = try Self.unitPoint(g.start, path: id)
                let b = try Self.unitPoint(g.end, path: id)
                guard a != b else { throw PaintError.invalidResource(id) }
                geometry = .linear(start: a, end: b)
            case "radial":
                let center = try Self.unitPoint(g.center, path: id)
                guard let a = g.startRadius, let b = g.endRadius,
                      Self.unit(a), Self.unit(b), a < b else { throw PaintError.invalidResource(id) }
                geometry = .radial(center: center, startRadius: a, endRadius: b)
            case "angular":
                let center = try Self.unitPoint(g.center, path: id)
                guard let a = g.startDegrees, let b = g.endDegrees, a.isFinite, b.isFinite,
                      b - a == 360, stops.first?.color == stops.last?.color
                else { throw PaintError.invalidResource(id) }
                geometry = .angular(center: center, startDegrees: a, endDegrees: b)
            default: throw PaintError.invalidResource(id)
            }
            gs[id] = GradientPreset(id: id, tokenPath: binding.stops, stops: stops,
                                    geometry: geometry, spread: spread, interpolation: interpolation)
        }
        gradients = gs

        guard manifest.meshPresets.count == 4 else { throw PaintError.invalidResource("mesh inventory") }
        var ms: [String: MeshPreset] = [:]
        for id in manifest.meshPresets.keys.sorted() {
            guard let m = manifest.meshPresets[id], m.kind == "mesh", m.width == 3, m.height == 3,
                  m.usage == "decorative", m.interpolation == "renderer-profile-pending",
                  m.points.count == 9, m.colors.count == 9 else { throw PaintError.invalidResource(id) }
            let points = try m.points.map { try Self.unitPoint($0, path: id) }
            try Self.validateGrid(points, path: id)
            let generation: MeshGeneration?
            if let g = m.generation {
                guard g.algorithm == "xorshift32-v1", g.materialized else {
                    throw PaintError.invalidResource("mesh recipe " + id)
                }
                let recipe = MeshGeneration(seed: g.seed, centerJitter: g.centerJitter, palette: g.palette)
                let materialized = try Self.materialize(recipe)
                guard points == materialized.0, m.colors == materialized.1 else {
                    throw PaintError.invalidResource("mesh materialization " + id)
                }
                // Validate unused palette entries too.
                for path in recipe.palette { _ = try design.color(path) }
                generation = recipe
            } else { generation = nil }
            let grid = MeshGrid(width: 3, height: 3, points: points, colorReferences: m.colors,
                                colors: try m.colors.map { try design.color($0) },
                                background: try design.color(m.background), smoothsColors: m.smoothsColors,
                                generation: generation)
            ms[id] = MeshPreset(id: id, grid: grid)
        }
        meshes = ms

        guard Set(manifest.drawingStyles.keys) == Set(DrawingStyleID.allCases.map(\.rawValue))
        else { throw PaintError.invalidResource("drawing style inventory") }
        var ds: [DrawingStyleID: DrawingStyle] = [:]
        for id in DrawingStyleID.allCases {
            guard let s = manifest.drawingStyles[id.rawValue] else { throw PaintError.invalidResource(id.rawValue) }
            if id == .precise {
                guard s.kind == "precise", s.roughness == nil, s.bowing == nil, s.spreadPx == nil,
                      s.passes == nil, s.preserveVertices == nil, s.seed == nil, s.fillStyle == nil
                else { throw PaintError.invalidResource(id.rawValue) }
                ds[id] = .precise
            } else {
                guard s.kind == "sketch", let r = s.roughness, Self.unit(r), let b = s.bowing, Self.unit(b),
                      let spread = s.spreadPx, spread.isFinite, (0...4).contains(spread),
                      let passes = s.passes, (1...4).contains(passes), s.preserveVertices == true,
                      let seed = s.seed, seed > 0, seed < 0x80000000,
                      let fill = s.fillStyle, let style = SketchFillStyle(rawValue: fill)
                else { throw PaintError.invalidResource(id.rawValue) }
                ds[id] = .sketch(SketchStyle(roughness: r, bowing: b, spreadPx: spread, passes: passes,
                                            preserveVertices: true, seed: seed, fillStyle: style))
            }
        }
        styles = ds
    }

    public var tilePresets: [TilePreset] { tiles }
    public var accessibilityCandidates: [TilePreset] { tiles.filter(\.accessibilityCandidate) }
    public var gradientIDs: [String] { gradients.keys.sorted() }
    public var meshIDs: [String] { meshes.keys.sorted() }

    /// Exact stable ID or exact catalog key; display labels are not aliases.
    public func tile(_ idOrKey: String) throws -> TilePreset {
        guard let t = tiles.first(where: { $0.id == idOrKey || $0.key == idOrKey })
        else { throw PaintError.unknownPreset("tile", idOrKey) }
        return t
    }
    public func gradient(_ id: String) throws -> GradientPreset {
        guard let g = gradients[id] else { throw PaintError.unknownPreset("gradient", id) }
        return g
    }
    public func mesh(_ id: String) throws -> MeshPreset {
        guard let m = meshes[id] else { throw PaintError.unknownPreset("mesh", id) }
        return m
    }
    public func drawingStyle(_ id: DrawingStyleID) throws -> DrawingStyle {
        guard let s = styles[id] else { throw PaintError.unknownPreset("drawingStyle", id.rawValue) }
        return s
    }

    public func resolve(tile b: TileBinding) throws -> ResolvedTilePaint {
        let t = try tile(b.preset)
        guard b.channels.count == 4,
              [b.cellPx.width, b.cellPx.height].allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 4096 }),
              [b.anchorPx.x, b.anchorPx.y, b.phaseCycles.x, b.phaseCycles.y].allSatisfy({
                  $0.isFinite && abs($0) <= 1_000_000
              }), b.rotationDegrees.isFinite, abs(b.rotationDegrees) <= 360
        else { throw PaintError.invalidBinding("tile geometry") }
        let colors = try b.channels.map { try design.color($0) }
        guard colors.allSatisfy({ $0.alpha == 1 }) else { throw PaintError.invalidBinding("tile opacity") }
        return ResolvedTilePaint(preset: t, channels: colors, cellPx: b.cellPx, anchorPx: b.anchorPx,
                                 phaseCycles: .init(x: Self.mod(b.phaseCycles.x, 1),
                                                    y: Self.mod(b.phaseCycles.y, 1)),
                                 rotationDegrees: Self.mod(b.rotationDegrees, 360))
    }

    public func resolve(_ request: PaintRequest) throws -> ResolvedPaintRequest {
        guard Self.unit(request.opacity) else { throw PaintError.invalidBinding("opacity") }
        let paint: ResolvedPaint
        switch request.paint {
        case .solid(let path): paint = .solid(try design.color(path))
        case .gradient(let id): paint = .gradient(try gradient(id))
        case .mesh(let id): paint = .mesh(try mesh(id))
        case .tile(let binding): paint = .tile(try resolve(tile: binding))
        }
        return ResolvedPaintRequest(paint: paint, drawingStyle: try drawingStyle(request.drawingStyle),
                                    fallback: request.fallback, opacity: request.opacity)
    }

    /// Generates a materialized 3x3 decorative grid from explicit operands.
    /// No renderer or system RNG is consulted. Fixed boundary, jitter <= 0.2.
    public func seededMesh(seed: UInt32, palette: [String], centerJitter: Double = 0.1,
                           background: String = "color.semantic.paper") throws -> MeshGrid {
        let recipe = MeshGeneration(seed: seed, centerJitter: centerJitter, palette: palette)
        let (points, refs) = try Self.materialize(recipe)
        // Every palette entry must resolve, even if not selected by this seed.
        for path in palette { _ = try design.color(path) }
        return MeshGrid(width: 3, height: 3, points: points, colorReferences: refs,
                        colors: try refs.map { try design.color($0) }, background: try design.color(background),
                        smoothsColors: true, generation: recipe)
    }

    private static func unit(_ x: Double) -> Bool { x.isFinite && (0...1).contains(x) }
    private static func point(_ a: [Double], path: String) throws -> PaintPoint {
        guard a.count == 2, a.allSatisfy(\.isFinite) else { throw PaintError.invalidResource(path) }
        return PaintPoint(x: a[0], y: a[1])
    }
    private static func size(_ a: [Double], path: String) throws -> PaintSize {
        let p = try point(a, path: path)
        return PaintSize(width: p.x, height: p.y)
    }
    private static func unitPoint(_ a: [Double]?, path: String) throws -> PaintPoint {
        guard let a, a.allSatisfy(unit) else { throw PaintError.invalidResource(path) }
        return try point(a, path: path)
    }
    private static func mod(_ a: Double, _ period: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: period)
        let result = r < 0 ? r + period : r
        // Guard rounding back to the excluded upper boundary and negative zero.
        return result == 0 || result == period ? 0 : result
    }

    private static func operation(_ op: RawOperation, id: String) throws -> TileOperation {
        let d = op.data
        guard let c = TileChannel(rawValue: op.channel), d.allSatisfy(\.isFinite)
        else { throw PaintError.invalidResource(id) }
        let primitive: TilePrimitive
        let bounds: [Double]
        switch op.kind {
        case "rect":
            guard d.count == 4, d[2] > 0, d[3] > 0 else { throw PaintError.invalidResource(id) }
            primitive = .rectangle(origin: .init(x: d[0], y: d[1]), size: .init(width: d[2], height: d[3]))
            bounds = [d[0], d[1], d[0]+d[2], d[1]+d[3]]
        case "circle":
            guard d.count == 3, d[2] > 0 else { throw PaintError.invalidResource(id) }
            primitive = .circle(center: .init(x: d[0], y: d[1]), radius: d[2])
            bounds = [d[0]-d[2], d[1]-d[2], d[0]+d[2], d[1]+d[2]]
        case "polygon":
            guard (6...512).contains(d.count), d.count % 2 == 0 else { throw PaintError.invalidResource(id) }
            primitive = .polygon(vertices: stride(from: 0, to: d.count, by: 2).map {
                PaintPoint(x: d[$0], y: d[$0+1])
            })
            bounds = d
        default: throw PaintError.invalidResource(id)
        }
        guard bounds.allSatisfy({ $0.isFinite && $0 >= -1-1e-9 && $0 <= 2+1e-9 })
        else { throw PaintError.invalidResource("tile envelope " + id) }
        return TileOperation(channel: c, primitive: primitive)
    }

    private static func regularGrid() -> [PaintPoint] {
        (0..<9).map { PaintPoint(x: Double($0 % 3) / 2, y: Double($0 / 3) / 2) }
    }
    private static func validateGrid(_ p: [PaintPoint], path: String) throws {
        guard p.count == 9, p.allSatisfy({ unit($0.x) && unit($0.y) }) else {
            throw PaintError.invalidResource(path)
        }
        let regular = regularGrid()
        guard (0..<9).allSatisfy({ $0 == 4 || p[$0] == regular[$0] }) else {
            throw PaintError.invalidResource("mesh boundary " + path)
        }
        for i in [0, 1, 3, 4] {
            let cell = [p[i], p[i+1], p[i+4], p[i+3]]
            for j in 0..<4 {
                let a = cell[j], b = cell[(j+1)%4], c = cell[(j+2)%4]
                let cross = (b.x-a.x)*(c.y-b.y) - (b.y-a.y)*(c.x-b.x)
                guard cross > 0 else { throw PaintError.invalidResource("mesh fold " + path) }
            }
        }
    }
    private static func materialize(_ recipe: MeshGeneration) throws -> ([PaintPoint], [String]) {
        guard recipe.seed != 0, recipe.centerJitter.isFinite, (0...0.2).contains(recipe.centerJitter),
              (1...64).contains(recipe.palette.count) else { throw PaintError.invalidBinding("mesh recipe") }
        var state = recipe.seed
        func draw() -> Double {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Double(state) / 4294967296.0
        }
        func center() -> Double {
            ((0.5 + (draw() - 0.5) * 2 * recipe.centerJitter) * 1e9).rounded(.toNearestOrEven) / 1e9
        }
        let x = center(), y = center()
        var points = regularGrid()
        points[4] = PaintPoint(x: x, y: y)
        let refs = (0..<9).map { _ in recipe.palette[Int(draw() * Double(recipe.palette.count))] }
        try validateGrid(points, path: "seeded")
        return (points, refs)
    }
}

private struct RawTiles: Decodable {
    let schema: String
    let status: String
    let channels: [String]
    let patterns: [RawTile]
}
private struct RawTile: Decodable {
    let id, key, family: String
    let previewCellPoints: [Double]
    let operations: [RawOperation]
}
private struct RawOperation: Decodable {
    let kind: String
    let channel: Int
    let data: [Double]
}
private struct RawIndex: Decodable {
    let version: Int
    let source, status: String
    let entries: [RawIndexEntry]
    let accessibilityCandidateIDs, channels: [String]
}
private struct RawIndexEntry: Decodable { let id, key, family, label, tier: String }
private struct RawGradient: Decodable {
    let type: String
    let value: [RawStop]
    enum CodingKeys: String, CodingKey { case type = "$type", value = "$value" }
}
private struct RawStop: Decodable { let position: Double; let color: SRGBColor }
private struct RawManifest: Decodable {
    let version: Int
    let status, gradientTokenDocument: String
    let gradientPresets: [String: RawGradientBinding]
    let meshPresets: [String: RawMesh]
    let drawingStyles: [String: RawStyle]
}
private struct RawGradientBinding: Decodable {
    let stops, kind, spread, interpolation, usage: String
    let geometry: RawGeometry
}
private struct RawGeometry: Decodable {
    let start, end, center: [Double]?
    let startRadius, endRadius, startDegrees, endDegrees: Double?
}
private struct RawMesh: Decodable {
    let kind, interpolation, usage, background: String
    let width, height: Int
    let points: [[Double]]
    let colors: [String]
    let smoothsColors: Bool
    let generation: RawGeneration?
}
private struct RawGeneration: Decodable {
    let algorithm: String
    let seed: UInt32
    let centerJitter: Double
    let palette: [String]
    let materialized: Bool
}
private struct RawStyle: Decodable {
    let kind: String
    let roughness, bowing, spreadPx: Double?
    let passes: Int?
    let preserveVertices: Bool?
    let seed: UInt32?
    let fillStyle: String?
}
