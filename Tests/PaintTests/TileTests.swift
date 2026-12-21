// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation
import Testing
@testable import Paint

@Suite struct TileCatalogTests {
    @Test func bundledCatalogHas58PatternsIn14Families() throws {
        let catalog = try TileCatalog.bundled()
        #expect(catalog.patterns.count == 58)
        #expect(catalog.families.count == 14)
        #expect(catalog.patterns.first?.id == "TIL-0001")
        #expect(catalog.patterns.filter(\.isAccessibilityCandidate).count == 8)
        #expect(catalog.patterns.allSatisfy { $0.channels.first == .background && !$0.operations.isEmpty })
    }

    @Test func lookupByIdAndKey() throws {
        let catalog = try TileCatalog.bundled()
        #expect(try catalog.pattern("dots.fine") == catalog.pattern("TIL-0001"))
        #expect(throws: TileCatalogError.unknownPattern("nope")) { try catalog.pattern("nope") }
    }

    @Test func catalogBytesMatchTheRhoeSource() throws {
        let url = try #require(PaintResources.bundle.url(forResource: "tile-catalog.rhoe-v2", withExtension: "json",
                                                 subdirectory: "Patterns"))
        // Same size as resources/tiles/catalog.candidate.v2.json in RHOE-Graphics (sha256 ac2f0f4f…).
        #expect(try Data(contentsOf: url).count == 193_696)
    }
}

@Suite struct TileSVGTests {
    let colors: [TileChannel: Color] = [.background: .white, .primary: .black,
                                        .secondary: .srgb(1, 0, 0), .tertiary: .srgb(0, 0, 1)]

    @Test func writesPatternElement() throws {
        let p = try TileCatalog.bundled().pattern("dots.fine")
        let svg = try p.svgPattern(id: "fill-1", fill: TileFill(pattern: p.key, colors: colors, cellWidth: 16))
        #expect(svg.hasPrefix("<pattern id=\"fill-1\" patternUnits=\"userSpaceOnUse\" width=\"16\" height=\"16\""))
        #expect(svg.contains("<circle cx=\"8\" cy=\"8\" r=\"0.88\" fill=\"#000000\"/>"))
        #expect(svg.contains("fill=\"#ffffff\""))
    }

    @Test func everyPatternRenders() throws {
        for p in try TileCatalog.bundled().patterns {
            let svg = try p.svgPattern(id: "t", fill: TileFill(pattern: p.key, colors: colors, cellWidth: 24))
            #expect(svg.hasSuffix("</pattern>"))
        }
    }

    @Test func edgeCrossingShapesAreWrapped() throws {
        let crossing = try TileCatalog.bundled().patterns.filter { p in
            p.operations.contains { let b = $0.primitive.bounds; return b.0 < 0 || b.1 < 0 || b.2 > 1 || b.3 > 1 }
        }
        #expect(!crossing.isEmpty)
        for p in crossing {
            let svg = try p.svgPattern(id: "t", fill: TileFill(pattern: p.key, colors: colors, cellWidth: 10))
            let shapes = svg.components(separatedBy: "fill=\"#").count - 1 - 1  // minus background
            #expect(shapes > p.operations.count, "\(p.key)")
        }
    }

    @Test func rejectsMissingChannelAndWideGamutColour() throws {
        let p = try TileCatalog.bundled().pattern("dots.fine")
        #expect(throws: TileSVGError.catalog(.missingChannel(.primary))) {
            try p.svgPattern(id: "t", fill: TileFill(pattern: p.key, colors: [.background: .white], cellWidth: 8))
        }
        let p3 = Color(.displayP3, 1, 0, 0)
        #expect(throws: TileSVGError.outOfGamut(.primary)) {
            try p.svgPattern(id: "t", fill: TileFill(pattern: p.key, colors: [.background: .white, .primary: p3],
                                                     cellWidth: 8))
        }
    }

    @Test func tilePaintRoundTripsThroughJSON() throws {
        let paint = Paint.tile(TileFill(pattern: "checks.classic", colors: colors, cellWidth: 12, phaseX: 0.5))
        let data = try JSONEncoder().encode(paint)
        #expect(try JSONDecoder().decode(Paint.self, from: data) == paint)
    }
}
