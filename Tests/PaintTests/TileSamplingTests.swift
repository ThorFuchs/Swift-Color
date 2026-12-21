// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation
import Testing
@testable import Paint

@Suite struct TileSamplingTests {
    let colors: [TileChannel: Color] = [.background: .white, .primary: .black,
                                        .secondary: .srgb(1, 0, 0), .tertiary: .srgb(0, 0, 1)]

    /// All 58 presets under four bindings (plain, phase, quarter turn, 30°) at 200 points each:
    /// the legacy cell phase converted with `fromCellPhase` paints the same channel as the donor.
    @Test func legacyCellPhaseConvertsToTheSamePixels() throws {
        let catalog = try TileCatalog.bundled()
        let ref = Reference.shared
        var compared = 0, mismatches: [String] = []
        for pattern in catalog.patterns {
            let perBinding = (ref.tiles[pattern.id] as! [String: [Double]]).mapValues { $0.map { Int($0) } }
            for b in ref.tileBindings {
                let cell = b["cell"] as! [Double], anchor = b["anchor"] as! [Double], phase = b["phaseCycles"] as! [Double]
                let fill = TileFill.fromCellPhase(pattern: pattern.id, colors: colors, cellWidth: cell[0], cellHeight: cell[1],
                                                  anchorX: anchor[0], anchorY: anchor[1], phaseCyclesX: phase[0],
                                                  phaseCyclesY: phase[1], rotation: b["rotation"] as! Double)
                let expected = perBinding[b["name"] as! String]!
                for (p, e) in zip(ref.tilePoints, expected) {
                    compared += 1
                    if pattern.channel(atX: p[0], y: p[1], fill: fill).rawValue != e {
                        mismatches.append("\(pattern.id) \(b["name"]!) \(p)")
                    }
                }
            }
        }
        #expect(compared == 58 * 4 * 200)
        #expect(mismatches.isEmpty, "\(mismatches.prefix(10))")
    }

    @Test func everyPatternRepeatsSeamlessly() throws {
        for pattern in try TileCatalog.bundled().patterns {
            for rotation in [0.0, 90, 180, 270] {
                let fill = TileFill(pattern: pattern.id, colors: colors, cellWidth: 16, cellHeight: 8, anchorX: 3,
                                    anchorY: -2, phaseX: 0.25, phaseY: 0.5, rotation: rotation)
                let (c, s) = TileFill.cosSin(rotation)
                for i in 0..<64 {
                    // Dyadic sample points: exact in binary, so the comparison is exact too.
                    let x = Double(i % 8) * 2.125 + 0.0625, y = Double(i / 8) * 1.0625 + 0.03125
                    let here = pattern.channel(atX: x, y: y, fill: fill)
                    #expect(pattern.channel(atX: x + c * 16, y: y + s * 16, fill: fill) == here, "\(pattern.id) \(rotation)")
                    #expect(pattern.channel(atX: x - s * 8, y: y + c * 8, fill: fill) == here, "\(pattern.id) \(rotation)")
                }
            }
        }
    }

    @Test func phaseMovesTheOriginAlongThePageAxes() throws {
        let fill = TileFill(pattern: "dots.fine", colors: colors, cellWidth: 20, anchorX: 5, anchorY: 1,
                            phaseX: 0.25, phaseY: 1.5, rotation: 30)
        #expect(fill.origin == (10, 11))
        let (u, v) = fill.cellCoordinates(x: 10, y: 11)
        #expect(u == 0 && v == 0)
        let legacy = TileFill.fromCellPhase(pattern: "dots.fine", colors: colors, cellWidth: 20, cellHeight: 10,
                                            anchorX: 0, anchorY: 0, phaseCyclesX: 0.25, phaseCyclesY: 0.5, rotation: 90)
        #expect(legacy.anchorX == 5 && legacy.anchorY == -5 && legacy.phaseX == 0 && legacy.phaseY == 0)
    }

    @Test func rasterFallbackUsesTheSameSampler() throws {
        let pattern = try TileCatalog.bundled().pattern("checks.classic")
        let fill = TileFill(pattern: pattern.id, colors: colors, cellWidth: 4)
        let raster = try pattern.raster(width: 8, height: 8, fill: fill)
        let firstPixel = pattern.color(atX: 0.5, y: 0.5, fill: fill)!
        let rgb = try RGBColor(firstPixel)
        #expect(Array(raster.rgba.prefix(3)) == [rgb.red, rgb.green, rgb.blue].map { UInt8(($0 * 255).rounded()) })
        let p3 = TileFill(pattern: pattern.id, colors: [.background: Color(.displayP3, 1, 0, 0), .primary: .black],
                          cellWidth: 4)
        #expect(throws: PaintRenderError.self) { try pattern.raster(width: 4, height: 4, fill: p3) }
    }
}
