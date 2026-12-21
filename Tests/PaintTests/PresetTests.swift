// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation
import Testing
@testable import Paint

/// Values produced by running Swift-Graphics-Design f37d137 itself
/// (Fixtures/GraphicsDesignReference). Numeric tolerance: the same formulas in the same order give
/// bit-identical results, so comparisons are exact unless a test says otherwise.
struct Reference: @unchecked Sendable {
    let root: [String: Any]

    static let shared: Reference = {
        let url = Bundle.module.url(forResource: "graphics-design-reference", withExtension: "json", subdirectory: "Fixtures")!
        // JSONDocument parses numbers with Double(String), which is exact on every platform.
        let doc = try! JSONDocument(parsing: try! Data(contentsOf: url))
        func any(_ d: JSONDocument) -> Any {
            switch d {
            case .object(let m): return Dictionary(uniqueKeysWithValues: m.map { ($0.key, any($0.value)) })
            case .array(let a): return a.map(any)
            case .string(let s): return s
            case .number(let v, _): return v
            case .bool(let b): return b
            case .null: return NSNull()
            }
        }
        return Reference(root: any(doc) as! [String: Any])
    }()

    func gradient(_ id: String) -> [String: Any] { (root["gradients"] as! [String: Any])[id] as! [String: Any] }
    func mesh(_ id: String) -> [String: Any] { (root["meshes"] as! [String: Any])[id] as! [String: Any] }
    var seeded: [String: Any] { root["seeded"] as! [String: Any] }
    var tiles: [String: Any] { root["tiles"] as! [String: Any] }
    var tileBindings: [[String: Any]] { root["tileBindings"] as! [[String: Any]] }
    var tilePoints: [[Double]] { root["tilePoints"] as! [[Double]] }
}

func rgba(_ c: RGBColor) -> [Double] { [c.red, c.green, c.blue, c.alpha] }

@Suite struct GradientPresetTests {
    @Test func twelveGradientsAndFourMeshesInSourceOrder() throws {
        let presets = try PaintPresets.bundled()
        #expect(presets.gradientIDs == ["ocean", "sunset", "aurora", "forest", "dawn", "midnight", "graphite", "orchid",
                                        "copper", "ice", "ember", "spectrum"])
        #expect(presets.meshIDs == ["aurora", "sorbet", "lagoon", "seeded-studio"])
        #expect(presets.status == "candidate")
        let kinds = presets.gradients.map { g -> String in
            switch g.geometry { case .linear: "linear"; case .radial: "radial"; case .angular: "angular" }
        }
        #expect(kinds.filter { $0 == "linear" }.count == 10 && kinds[9] == "radial" && kinds[11] == "angular")
        #expect(presets.gradients.allSatisfy { $0.spread == .pad && $0.interpolation == .srgbPremultiplied })
        #expect(try presets.gradient("spectrum").stops.count == 8)
        #expect(try presets.gradient("ice").geometry == .radial(center: .init(x: 0.5, y: 0.5), startRadius: 0, endRadius: 0.5))
    }

    @Test func gradientTokenProjectionIsByteIdentical() throws {
        let presets = try PaintPresets.bundled()
        #expect(presets.gradientTokenData() == (try PaintPresets.bundledGradientTokenData()))
    }

    @Test func stopsRampAndSpatialColoursMatchTheDonor() throws {
        let presets = try PaintPresets.bundled()
        for g in presets.gradients {
            let ref = Reference.shared.gradient(g.id)
            let stops = ref["stops"] as! [[Double]]
            #expect(g.stops.map { [$0.position] + $0.color.components + [$0.color.alpha] } == stops, "\(g.id) stops")
            let ramp = ref["ramp"] as! [[Double]]
            for (i, expected) in ramp.enumerated() {
                #expect(rgba(g.sample(at: Double(i) / 100)) == expected, "\(g.id) at \(i)%")
            }
            let frame = PaintFrame(x: 10, y: 20, width: 300, height: 120)
            // Radial and angular positions go through hypot and atan2, whose last bit differs
            // between libm implementations (glibc made the fixture; Darwin differs by 1 ulp).
            for row in ref["spatial"] as! [[Double]] {
                let found = rgba(g.color(atX: row[0], y: row[1], in: frame))
                #expect(zip(found, row[2...]).allSatisfy { abs($0 - $1) <= 1e-12 }, "\(g.id) at \(row[0]),\(row[1])")
            }
        }
    }

    @Test func midpointsAndClosedSpectrum() throws {
        let presets = try PaintPresets.bundled()
        let ocean = try presets.gradient("ocean")
        #expect(ocean.sample(at: 0.5) == ocean.stops[1].color.srgb)
        let spectrum = try presets.gradient("spectrum")
        #expect(spectrum.sample(at: 0) == spectrum.sample(at: 1))
        // Angular: zero points right and grows clockwise (y down).
        let frame = PaintFrame(width: 100, height: 100)
        #expect(spectrum.color(atX: 100, y: 50, in: frame) == spectrum.sample(at: 0))
        #expect(spectrum.color(atX: 50, y: 100, in: frame) == spectrum.sample(at: 0.25))
    }

    @Test func colorGradientBridgeAgreesWithThePresetSampler() throws {
        for g in try PaintPresets.bundled().gradients {
            let ramp = g.colorGradient
            for i in 0...20 {
                let t = Double(i) / 20
                let s = ramp.sample(at: t)
                let a = try RGBColor(s.color, alpha: s.opacity), b = g.sample(at: t)
                for (x, y) in zip(rgba(a), rgba(b)) { #expect(abs(x - y) < 1e-9, "\(g.id) at \(t)") }
            }
        }
    }

    @Test func transparencyIsInterpolatedPremultiplied() throws {
        let presets = try PaintPresets(gradientTokens: Data(#"""
            {"gradient": {"fade": {"$type": "gradient", "$value": [
              {"color": {"colorSpace": "srgb", "components": [1, 0, 0], "alpha": 1}, "position": 0},
              {"color": {"colorSpace": "srgb", "components": [0, 0, 1], "alpha": 0}, "position": 1}]}}}
            """#.utf8), presets: Data(#"""
            {"version": 1, "status": "test", "gradientPresets": {"fade": {"stops": "gradient.fade", "kind": "linear",
              "geometry": {"start": [0, 0], "end": [1, 0]}, "spread": "pad", "interpolation": "srgb-premultiplied",
              "usage": "decorative"}}, "meshPresets": {}}
            """#.utf8), catalog: ColorCatalog.bundled())
        let fade = try presets.gradient("fade")
        let mid = fade.sample(at: 0.5)
        #expect(mid == RGBColor(red: 1, green: 0, blue: 0, alpha: 0.5), "no blue bleeds in from the transparent stop")
        #expect(fade.support(on: .svg) != .exact)
        let svgStops = fade.straightAlphaStops(segments: 4)
        #expect(svgStops.count == 5 && svgStops[2].color == mid)
        #expect(try fade.svgGradient(id: "f").contains("stop-opacity=\"0.5\""))
        #expect(try fade.cssGradient() == "linear-gradient(to right, #ff0000 0%, rgb(0 0 255 / 0) 100%)")
    }

    @Test func svgAndCSSAdapters() throws {
        let presets = try PaintPresets.bundled()
        let ocean = try presets.gradient("ocean")
        let svg = try ocean.svgGradient(id: "ocean")
        #expect(svg.hasPrefix("<linearGradient id=\"ocean\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\">"))
        #expect(svg.contains("<stop offset=\"0.5\" stop-color=\"#00b2c8\"/>"))
        #expect(try ocean.cssGradient().hasPrefix("linear-gradient(to bottom right, #01214"))
        let ice = try presets.gradient("ice")
        #expect(try ice.svgGradient(id: "ice").hasPrefix("<radialGradient id=\"ice\" cx=\"0.5\" cy=\"0.5\" r=\"0.5\">"))
        #expect(try ice.cssGradient().hasPrefix("radial-gradient(ellipse 50% 50% at 50% 50%, "))
        let spectrum = try presets.gradient("spectrum")
        #expect(throws: PaintRenderError.self) { try spectrum.svgGradient(id: "s") }
        #expect(try spectrum.cssGradient().hasPrefix("conic-gradient(from 90deg at 50% 50%, "))
        #expect(throws: PaintRenderError.invalidIdentifier("a b")) { try ocean.svgGradient(id: "a b") }
        #expect(ocean.support(on: .svg) == .exact && ocean.support(on: .css) == .exact)
        #expect(spectrum.support(on: .svg) != .exact && spectrum.support(on: .raster) == .exact)
        let raster = try spectrum.raster(width: 8, height: 8)
        #expect(raster.rgba.count == 256 && raster.pam.starts(with: Data("P7\n".utf8)))
    }

    @Test func wideGamutStopsAreRejectedForEncodedSRGBInterpolation() throws {
        #expect(throws: PaintPresetError.self) {
            try PaintPresets(gradientTokens: Data(#"""
                {"gradient": {"p3": {"$type": "gradient", "$value": [
                  {"color": {"colorSpace": "display-p3", "components": [1, 0, 0], "alpha": 1}, "position": 0},
                  {"color": "{color.named.white}", "position": 1}]}}}
                """#.utf8), presets: Data(#"""
                {"version": 1, "status": "test", "gradientPresets": {"p3": {"stops": "gradient.p3", "kind": "linear",
                  "geometry": {"start": [0, 0], "end": [1, 0]}, "spread": "pad", "interpolation": "srgb-premultiplied"}},
                 "meshPresets": {}}
                """#.utf8), catalog: ColorCatalog.bundled())
        }
    }

    @Test func drawingStylesAreRefusedHere() throws {
        #expect(throws: PaintPresetError.self) {
            try PaintPresets(gradientTokens: Data(#"{"gradient": {}}"#.utf8), presets: Data(#"""
                {"version": 1, "status": "x", "gradientPresets": {}, "meshPresets": {}, "drawingStyles": {}}
                """#.utf8), catalog: ColorCatalog.bundled())
        }
    }
}

@Suite struct MeshPresetTests {
    @Test func meshGeometryColoursAndPreviewMatchTheDonor() throws {
        let presets = try PaintPresets.bundled()
        let catalog = try ColorCatalog.bundled()
        let paper = try catalog.named("white")  // color.semantic.paper in the donor's light theme
        #expect(rgba(paper.srgb!) == Reference.shared.root["paper"] as! [Double])
        for m in presets.meshes {
            let ref = Reference.shared.mesh(m.id)
            #expect(m.points.map { [$0.x, $0.y] } == ref["points"] as! [[Double]], "\(m.id)")
            #expect(m.colorPaths == ref["colors"] as! [String])
            #expect(m.backgroundPath == "color.semantic.paper" && m.smoothsColors)
            let resolved = try m.resolved(in: catalog, background: paper)
            let preview = ref["preview"] as! [[Double]]
            for j in 0...20 {
                for i in 0...20 {
                    let c = resolved.previewColor(at: PaintPoint(x: Double(i) / 20, y: Double(j) / 20))
                    #expect(rgba(c) == preview[j * 21 + i], "\(m.id) at \(i),\(j)")
                }
            }
        }
    }

    @Test func semanticBackgroundIsLeftToTheStyleLayer() throws {
        let mesh = try PaintPresets.bundled().mesh("aurora")
        #expect(throws: PaintPresetError.unresolvedReference("color.semantic.paper")) {
            try mesh.resolved(in: ColorCatalog.bundled())
        }
    }

    @Test func seededGenerationIsDeterministicAndMatchesTheDonor() throws {
        let presets = try PaintPresets.bundled()
        let catalog = try ColorCatalog.bundled()
        let studio = try presets.mesh("seeded-studio")
        #expect(studio.generation?.seed == 1729 && studio.generation?.algorithm == "xorshift32-v1")
        let palette = ["color.ramp.violet.600", "color.ramp.blue.400", "color.ramp.teal.300", "color.ramp.rose.400",
                       "color.ramp.amber.200"]
        for (seed, value) in Reference.shared.seeded {
            let ref = value as! [String: Any]
            let m = try presets.seededMesh(seed: UInt32(seed)!, palette: palette, centerJitter: 0.15, catalog: catalog)
            #expect(m.points.map { [$0.x, $0.y] } == ref["points"] as! [[Double]], "seed \(seed)")
            #expect(m.colorPaths == ref["colors"] as! [String], "seed \(seed)")
        }
        #expect(throws: PaintPresetError.self) { try presets.seededMesh(seed: 0, palette: palette, catalog: catalog) }
        #expect(throws: PaintPresetError.self) {
            try presets.seededMesh(seed: 1, palette: palette, centerJitter: 0.3, catalog: catalog)
        }
    }

    @Test func meshFallbackAndSupport() throws {
        let catalog = try ColorCatalog.bundled()
        let mesh = try PaintPresets.bundled().mesh("lagoon")
        let raster = try mesh.resolved(in: catalog, background: catalog.named("white")).raster(width: 16, height: 12)
        #expect(raster.width == 16 && raster.rgba.count == 16 * 12 * 4)
        #expect(mesh.support(on: .svg) != .exact && mesh.support(on: .css) != .exact)
        #expect(throws: PaintRenderError.invalidSize) { try mesh.resolved(in: catalog, background: catalog.named("white")).raster(width: 0, height: 1) }
    }
}
