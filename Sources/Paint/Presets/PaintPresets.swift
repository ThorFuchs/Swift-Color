// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

/// A point in a normalized geometry box: 0…1 on both axes, y down.
public struct PaintPoint: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// The bundled gradient and mesh presets with their concrete colours.
///
/// Twelve DTCG `gradient` tokens (`gradient.<id>`) with their geometry, spread
/// and interpolation, and four 3×3 mesh presets, one of them generated from a
/// seed. Colours are concrete values or paths into ``ColorCatalog``; semantic
/// paths such as the mesh background `color.semantic.paper` are kept as
/// references and resolved by the caller (the style layer owns them).
///
/// ```swift
/// let presets = try PaintPresets.bundled()
/// let ocean = try presets.gradient("ocean")
/// ocean.sample(at: 0.25)                     // premultiplied sRGB, as authored
/// try ocean.svgGradient(id: "ocean")          // <linearGradient …>
/// let mesh = try presets.mesh("aurora").resolved(in: .bundled(), background: paper)
/// ```
public struct PaintPresets: Sendable {
    public let gradients: [GradientPreset]
    public let meshes: [MeshPreset]
    /// Qualification status of the preset manifest (`candidate`).
    public let status: String

    public var gradientIDs: [String] { gradients.map(\.id) }
    public var meshIDs: [String] { meshes.map(\.id) }

    public func gradient(_ id: String) throws(PaintPresetError) -> GradientPreset {
        guard let g = gradients.first(where: { $0.id == id }) else { throw .unknownPreset(kind: "gradient", id: id) }
        return g
    }

    public func mesh(_ id: String) throws(PaintPresetError) -> MeshPreset {
        guard let m = meshes.first(where: { $0.id == id }) else { throw .unknownPreset(kind: "mesh", id: id) }
        return m
    }

    /// The bundled DTCG gradient token document exactly as shipped (`{"gradient": {…}}`).
    public static func bundledGradientTokenData() throws(PaintPresetError) -> Data { try resource("gradients.tokens") }

    /// The bundled presets, validated against the bundled ``ColorCatalog``.
    public static func bundled() throws(PaintPresetError) -> PaintPresets {
        let catalog: ColorCatalog
        do { catalog = try ColorCatalog.bundled() } catch { throw .catalog(error) }
        return try PaintPresets(gradientTokens: resource("gradients.tokens"), presets: resource("paint-presets"),
                                catalog: catalog)
    }

    static func resource(_ name: String) throws(PaintPresetError) -> Data {
        guard let url = PaintResources.bundle.url(forResource: name, withExtension: "json", subdirectory: "Presets") else {
            throw .missingResource(name)
        }
        do { return try Data(contentsOf: url) } catch { throw .missingResource(name) }
    }

    /// Reads a DTCG gradient token document and the preset manifest that gives each gradient its
    /// geometry. Gradient stops may be literal colours or aliases into `catalog`; mesh colours are
    /// catalogue paths. Every check names the preset.
    public init(gradientTokens: Data, presets: Data, catalog: ColorCatalog) throws(PaintPresetError) {
        let tokens = try Self.parse(gradientTokens, "gradient tokens")
        let manifest = try Self.parse(presets, "paint presets")
        guard tokens.keys == ["gradient"], let gradientTokens = tokens["gradient"]?.members else {
            throw .invalidResource(path: "gradient", reason: "the token document has exactly one group, gradient")
        }
        guard manifest["version"]?.intValue == 1, let status = manifest["status"]?.stringValue,
              let bindings = manifest["gradientPresets"]?.members, let meshes = manifest["meshPresets"]?.members else {
            throw .invalidResource(path: "", reason: "expected version 1, status, gradientPresets and meshPresets")
        }
        let extra = Set(manifest.keys).subtracting(["version", "status", "gradientTokenDocument", "gradientPresets",
                                                    "meshPresets"])
        guard extra.isEmpty else {
            throw .invalidResource(path: "", reason: "unsupported members \(extra.sorted()); drawing styles belong to the style layer")
        }
        guard gradientTokens.map(\.key) == bindings.map(\.key) else {
            throw .invalidResource(path: "gradientPresets", reason: "presets and gradient tokens must list the same ids in the same order")
        }
        var gradients: [GradientPreset] = []
        for (token, binding) in zip(gradientTokens, bindings) {
            gradients.append(try GradientPreset(id: token.key, token: token.value, binding: binding.value, catalog: catalog))
        }
        var meshPresets: [MeshPreset] = []
        for m in meshes {
            meshPresets.append(try MeshPreset(id: m.key, json: m.value, catalog: catalog))
        }
        self.gradients = gradients; self.meshes = meshPresets; self.status = status
    }

    /// The gradients as a DTCG 2025.10 token document in canonical form. For the bundled presets
    /// it is byte-identical to ``bundledGradientTokenData()``.
    public func gradientTokenData() -> Data {
        JSONDocument.object([.init("gradient", .object(gradients.map { .init($0.id, $0.dtcgToken()) }))]).canonicalData()
    }

    /// Materializes a 3×3 mesh from a seed (`xorshift32-v1`). No system random source is used.
    public func seededMesh(seed: UInt32, palette: [String], centerJitter: Double = 0.1,
                           background: String = "color.semantic.paper",
                           catalog: ColorCatalog) throws(PaintPresetError) -> MeshPreset {
        let generation = MeshGeneration(seed: seed, centerJitter: centerJitter, palette: palette)
        let (points, colors) = try generation.materialize()
        for path in palette where !catalog.contains(path) {
            throw .invalidResource(path: "seeded", reason: "palette entry \(path) is not in the colour catalogue")
        }
        return MeshPreset(id: "seeded-\(seed)", width: 3, height: 3, points: points, colorPaths: colors,
                          backgroundPath: background, smoothsColors: true, usage: "decorative", generation: generation)
    }

    static func parse(_ data: Data, _ name: String) throws(PaintPresetError) -> JSONDocument {
        do { return try JSONDocument(parsing: data) } catch {
            switch error {
            case .duplicateKey(let p): throw .invalidResource(path: p, reason: "duplicate key in \(name)")
            case .malformed(let o, let r): throw .invalidResource(path: "", reason: "\(name): malformed JSON at byte \(o): \(r)")
            }
        }
    }
}

public enum PaintPresetError: Error, Hashable, Sendable, CustomStringConvertible {
    case missingResource(String)
    case invalidResource(path: String, reason: String)
    case unknownPreset(kind: String, id: String)
    /// A colour reference that the catalogue does not hold, such as a semantic role.
    case unresolvedReference(String)
    case catalog(ColorCatalogError)

    public var description: String {
        switch self {
        case .missingResource(let n): "resource \(n) is missing from the bundle"
        case .invalidResource(let p, let r): "\(p): \(r)"
        case .unknownPreset(let k, let id): "no \(k) preset \(id)"
        case .unresolvedReference(let p):
            "\(p) is not a catalogue colour; resolve it in the style layer and pass the value"
        case .catalog(let e): e.description
        }
    }
}

// MARK: - Gradients

/// A gradient preset: a DTCG gradient token plus the geometry it is drawn with.
public struct GradientPreset: Hashable, Sendable, Identifiable {
    public struct Stop: Hashable, Sendable {
        /// Position in 0…1.
        public let position: Double
        /// The concrete colour.
        public let color: ColorValue
        /// The catalogue path, when the token stop is an alias.
        public let reference: String?
    }

    public enum Geometry: Hashable, Sendable {
        /// Start and end in the normalized geometry box, y down.
        case linear(start: PaintPoint, end: PaintPoint)
        /// Circle around `center` in the normalized box (an ellipse on a non-square shape).
        case radial(center: PaintPoint, startRadius: Double, endRadius: Double)
        /// Sweep around `center`; 0° points right and angles grow clockwise (y down).
        case angular(center: PaintPoint, startDegrees: Double, endDegrees: Double)
    }

    public enum Interpolation: String, Hashable, Sendable {
        /// Encoded sRGB with premultiplied alpha, the CSS and Canvas default.
        case srgbPremultiplied = "srgb-premultiplied"
    }

    public let id: String
    /// The DTCG token path of the stops, `gradient.<id>`.
    public let tokenPath: String
    public let stops: [Stop]
    public let geometry: Geometry
    public let spread: ColorGradient.Spread
    public let interpolation: Interpolation
    /// `decorative` for every bundled preset.
    public let usage: String

    init(id: String, token: JSONDocument, binding: JSONDocument, catalog: ColorCatalog) throws(PaintPresetError) {
        func fail(_ reason: String) -> PaintPresetError { .invalidResource(path: "gradient.\(id)", reason: reason) }
        guard Set(token.keys) == ["$type", "$value"], token["$type"]?.stringValue == "gradient",
              let raw = token["$value"]?.elements, raw.count >= 2 else {
            throw fail("a gradient token has $type gradient and at least two stops")
        }
        var stops: [Stop] = []
        for (i, s) in raw.enumerated() {
            guard Set(s.keys) == ["color", "position"], let position = s["position"]?.doubleValue,
                  (0...1).contains(position) else { throw fail("stop \(i) needs color and a position in 0…1") }
            guard position >= (stops.last?.position ?? 0) else { throw fail("stop \(i) is before the previous stop") }
            let color: ColorValue, reference: String?
            if let alias = s["color"]?.stringValue {
                guard alias.hasPrefix("{"), alias.hasSuffix("}") else { throw fail("stop \(i) colour must be an alias or a value") }
                reference = String(alias.dropFirst().dropLast())
                do { color = try catalog.value(reference!) } catch { throw .catalog(error) }
            } else {
                do { color = try ColorCatalog.literal(s["color"]!, path: "gradient.\(id)[\(i)]").0 } catch { throw .catalog(error) }
                reference = nil
            }
            stops.append(Stop(position: position, color: color, reference: reference))
        }
        guard stops.first?.position == 0, stops.last?.position == 1 else { throw fail("stops must start at 0 and end at 1") }
        guard binding["stops"]?.stringValue == "gradient.\(id)" else { throw fail("preset must bind gradient.\(id)") }
        guard let spread = binding["spread"]?.stringValue.flatMap(ColorGradient.Spread.init(rawValue:)) else {
            throw fail("unknown spread")
        }
        guard let interpolation = binding["interpolation"]?.stringValue.flatMap(Interpolation.init(rawValue:)) else {
            throw fail("unsupported interpolation")
        }
        for (i, s) in stops.enumerated() where (try? s.color.rgbColor()) == nil {
            throw fail("stop \(i) is outside sRGB and cannot be interpolated in encoded sRGB")
        }
        let g = binding["geometry"]
        func unit(_ v: Double?) -> Bool { v.map { $0.isFinite && (0...1).contains($0) } ?? false }
        func point(_ key: String) throws(PaintPresetError) -> PaintPoint {
            guard let a = g?[key]?.elements?.compactMap(\.doubleValue), a.count == 2, a.allSatisfy({ unit($0) }) else {
                throw fail("geometry.\(key) must be a point in the unit box")
            }
            return PaintPoint(x: a[0], y: a[1])
        }
        let geometry: Geometry
        switch binding["kind"]?.stringValue {
        case "linear":
            let a = try point("start"), b = try point("end")
            guard a != b else { throw fail("start and end coincide") }
            geometry = .linear(start: a, end: b)
        case "radial":
            let c = try point("center")
            guard let r0 = g?["startRadius"]?.doubleValue, let r1 = g?["endRadius"]?.doubleValue,
                  unit(r0), unit(r1), r0 < r1 else { throw fail("radii must satisfy 0 ≤ start < end ≤ 1") }
            geometry = .radial(center: c, startRadius: r0, endRadius: r1)
        case "angular":
            let c = try point("center")
            guard let a0 = g?["startDegrees"]?.doubleValue, let a1 = g?["endDegrees"]?.doubleValue, a1 - a0 == 360,
                  stops.first?.color == stops.last?.color else {
                throw fail("an angular gradient spans 360° and closes on its first colour")
            }
            geometry = .angular(center: c, startDegrees: a0, endDegrees: a1)
        default: throw fail("kind must be linear, radial or angular")
        }
        self.id = id; self.tokenPath = "gradient.\(id)"; self.stops = stops; self.geometry = geometry
        self.spread = spread; self.interpolation = interpolation
        self.usage = binding["usage"]?.stringValue ?? "decorative"
    }

    func dtcgToken() -> JSONDocument {
        .object([
            .init("$type", .string("gradient")),
            .init("$value", .array(stops.map { s in
                let color: JSONDocument = s.reference.map { .string("{\($0)}") } ?? .object([
                    .init("colorSpace", .string(s.color.colorSpace.rawValue)),
                    .init("components", .array(s.color.components.map(JSONDocument.number))),
                    .init("alpha", JSONDocument.number(s.color.alpha)),
                ])
                return .object([.init("color", color), .init("position", JSONDocument.number(s.position))])
            })),
        ])
    }

    /// The ramp as a ColorKit gradient in encoded sRGB (premultiplied), for consumers that work
    /// with ``ColorGradient``. Locations, opacity and spread are carried over unchanged.
    public var colorGradient: ColorGradient {
        // Validated at load: locations ordered in 0…1, alpha in 0…1.
        try! ColorGradient(stops: stops.map { .init($0.color.color, at: $0.position, opacity: $0.color.alpha) },
                           interpolation: .srgb, spread: spread)
    }
}

// MARK: - Meshes

/// The seed recipe of a generated mesh (`xorshift32-v1`).
public struct MeshGeneration: Hashable, Sendable {
    public let seed: UInt32
    /// Maximum displacement of the centre point, 0…0.2 of the box.
    public let centerJitter: Double
    /// Catalogue paths the generator picks from.
    public let palette: [String]
    public var algorithm: String { "xorshift32-v1" }

    public init(seed: UInt32, centerJitter: Double, palette: [String]) {
        self.seed = seed; self.centerJitter = centerJitter; self.palette = palette
    }

    /// The nine points and colour paths. Same seed, same result on every platform: a 32-bit
    /// xorshift (13, 17, 5), the centre rounded to 1e-9, one draw per colour.
    public func materialize() throws(PaintPresetError) -> ([PaintPoint], [String]) {
        guard seed != 0, centerJitter.isFinite, (0...0.2).contains(centerJitter), (1...64).contains(palette.count) else {
            throw .invalidResource(path: "mesh recipe", reason: "seed ≠ 0, jitter in 0…0.2 and 1…64 palette entries")
        }
        var state = seed
        func draw() -> Double {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Double(state) / 4294967296.0
        }
        func center() -> Double { ((0.5 + (draw() - 0.5) * 2 * centerJitter) * 1e9).rounded(.toNearestOrEven) / 1e9 }
        let x = center(), y = center()
        var points = MeshPreset.regularGrid
        points[4] = PaintPoint(x: x, y: y)
        let colors = (0..<9).map { _ in palette[Int(draw() * Double(palette.count))] }
        try MeshPreset.validate(points, id: "seeded")
        return (points, colors)
    }
}

/// A 3×3 mesh gradient: nine control points in the unit box (only the centre moves) and one
/// colour per point.
public struct MeshPreset: Hashable, Sendable, Identifiable {
    public let id: String
    public let width: Int
    public let height: Int
    /// Row-major control points, y down.
    public let points: [PaintPoint]
    /// Catalogue path per point.
    public let colorPaths: [String]
    /// Colour behind and outside the mesh; a semantic path for the bundled presets.
    public let backgroundPath: String
    public let smoothsColors: Bool
    public let usage: String
    /// The recipe of a generated mesh; its materialized points and colours are stored above.
    public let generation: MeshGeneration?
    /// No portable patch interpolation is fixed yet: renderers draw with their own profile.
    public var interpolationProfile: String { "renderer-profile-pending" }

    init(id: String, width: Int, height: Int, points: [PaintPoint], colorPaths: [String], backgroundPath: String,
         smoothsColors: Bool, usage: String, generation: MeshGeneration?) {
        self.id = id; self.width = width; self.height = height; self.points = points; self.colorPaths = colorPaths
        self.backgroundPath = backgroundPath; self.smoothsColors = smoothsColors; self.usage = usage
        self.generation = generation
    }

    init(id: String, json m: JSONDocument, catalog: ColorCatalog) throws(PaintPresetError) {
        func fail(_ reason: String) -> PaintPresetError { .invalidResource(path: "mesh.\(id)", reason: reason) }
        guard m["kind"]?.stringValue == "mesh", m["width"]?.intValue == 3, m["height"]?.intValue == 3,
              m["interpolation"]?.stringValue == "renderer-profile-pending",
              let rawPoints = m["points"]?.elements, rawPoints.count == 9,
              let rawColors = m["colors"]?.elements?.compactMap(\.stringValue), rawColors.count == 9,
              let background = m["background"]?.stringValue, let smooth = m["smoothsColors"]?.boolValue else {
            throw fail("a 3×3 mesh with nine points, nine colour paths, background and smoothsColors")
        }
        var points: [PaintPoint] = []
        for p in rawPoints {
            guard let a = p.elements?.compactMap(\.doubleValue), a.count == 2 else { throw fail("points are [x, y]") }
            points.append(PaintPoint(x: a[0], y: a[1]))
        }
        try Self.validate(points, id: id)
        for path in rawColors where !catalog.contains(path) {
            throw fail("colour \(path) is not in the colour catalogue")
        }
        var generation: MeshGeneration?
        if let g = m["generation"] {
            guard g["algorithm"]?.stringValue == "xorshift32-v1", g["materialized"]?.boolValue == true,
                  let seed = g["seed"]?.intValue.flatMap(UInt32.init(exactly:)), let jitter = g["centerJitter"]?.doubleValue,
                  let palette = g["palette"]?.elements?.compactMap(\.stringValue) else {
                throw fail("generation needs algorithm xorshift32-v1, seed, centerJitter, palette and materialized: true")
            }
            let recipe = MeshGeneration(seed: seed, centerJitter: jitter, palette: palette)
            let (p, c) = try recipe.materialize()
            guard p == points, c == rawColors else { throw fail("stored points or colours differ from the seed") }
            for path in palette where !catalog.contains(path) { throw fail("palette entry \(path) is not in the catalogue") }
            generation = recipe
        }
        self.init(id: id, width: 3, height: 3, points: points, colorPaths: rawColors, backgroundPath: background,
                  smoothsColors: smooth, usage: m["usage"]?.stringValue ?? "decorative", generation: generation)
    }

    static let regularGrid: [PaintPoint] = (0..<9).map { PaintPoint(x: Double($0 % 3) / 2, y: Double($0 / 3) / 2) }

    /// Fixed boundary on the unit box; each of the four cells stays convex and unfolded.
    static func validate(_ p: [PaintPoint], id: String) throws(PaintPresetError) {
        guard p.count == 9, p.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else {
            throw .invalidResource(path: "mesh.\(id)", reason: "nine points in the unit box")
        }
        guard (0..<9).allSatisfy({ $0 == 4 || p[$0] == regularGrid[$0] }) else {
            throw .invalidResource(path: "mesh.\(id)", reason: "only the centre point may move")
        }
        for i in [0, 1, 3, 4] {
            let cell = [p[i], p[i + 1], p[i + 4], p[i + 3]]
            for j in 0..<4 {
                let a = cell[j], b = cell[(j + 1) % 4], c = cell[(j + 2) % 4]
                guard (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0 else {
                    throw .invalidResource(path: "mesh.\(id)", reason: "cell \(i) folds")
                }
            }
        }
    }

    /// The mesh with concrete colours. The background comes from `catalog` unless given; the
    /// bundled presets use `color.semantic.paper`, which only the style layer can resolve.
    public func resolved(in catalog: ColorCatalog, background: ColorValue? = nil) throws(PaintPresetError) -> ResolvedMesh {
        var colors: [ColorValue] = []
        for path in colorPaths {
            do { colors.append(try catalog.value(path)) } catch { throw .catalog(error) }
        }
        let bg: ColorValue
        if let background { bg = background } else {
            guard catalog.contains(backgroundPath) else { throw .unresolvedReference(backgroundPath) }
            do { bg = try catalog.value(backgroundPath) } catch { throw .catalog(error) }
        }
        return ResolvedMesh(width: width, height: height, points: points, colors: colors, background: bg,
                            smoothsColors: smoothsColors)
    }
}

/// A mesh with concrete colours, ready for a renderer.
public struct ResolvedMesh: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let points: [PaintPoint]
    public let colors: [ColorValue]
    public let background: ColorValue
    public let smoothsColors: Bool
}

enum PaintResources {
    /// The resource bundle of the Paint module (tile catalogue and presets).
    static var bundle: Bundle { Bundle.module }
}
