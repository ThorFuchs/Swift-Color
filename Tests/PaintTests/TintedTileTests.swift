// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Testing
@testable import Paint

@Suite struct TintedTileTests {
    let blue = RGBColor(hex: "#0088FF")!, white = RGBColor(hex: "#FFFFFF")!

    /// Every pattern has all its channels in shades of the colour, which SVG can write.
    @Test func everyPatternTakesOneColour() throws {
        for pattern in try TileCatalog.bundled().patterns {
            let fill = TileFill(pattern, color: blue, page: white)
            #expect(Set(fill.colors.keys) == Set(pattern.channels), "\(pattern.key)")
            #expect(abs(fill.cellHeight / fill.cellWidth - pattern.cellAspect) < 1e-12)
            let svg = try pattern.svgPattern(id: "p", fill: fill)
            // Gingham mixes two shades and never shows the colour itself.
            #expect(svg.contains("#0088ff") == pattern.channels.contains(.primary), "\(pattern.key)")
            #expect(svg.components(separatedBy: "fill=").count - 2 == pattern.shapes(width: fill.cellWidth, height: fill.cellHeight).count, "\(pattern.key)")
        }
        let dots = TileFill(try TileCatalog.bundled().pattern("dots.fine"), color: blue, page: white, ground: blue, cellWidth: 12)
        #expect(try dots.cellWidth == 12 && dots.cellHeight == 12 && dots.colors[.background]?.hex() == "#0088ff")
    }

    @Test func hexagonsStayRegular() throws {
        let catalog = try TileCatalog.bundled()
        #expect(abs(try catalog.pattern("tessellation.hexagon").cellAspect - 1 / 3.0.squareRoot()) < 1e-3)
        #expect(catalog.patterns.count { abs($0.cellAspect - 1) > 1e-6 } == 9)
    }

    /// The shapes show what the sampler shows, also across the edges of the cell.
    @Test func shapesMeetTheSampler() throws {
        for pattern in try TileCatalog.bundled().patterns {
            let fill = TileFill(pattern, color: blue, page: white, cellWidth: 20), shapes = pattern.shapes(width: 20, height: fill.cellHeight)
            var wrong = 0
            for i in 0..<17 {
                for j in 0..<17 {
                    let x = (Double(i) + 0.4317) * 20 / 17, y = (Double(j) + 0.2718) * fill.cellHeight / 17
                    let top = shapes.last { $0.outline.contains(x, y) }?.channel ?? .background
                    if top != pattern.channel(atX: x, y: y, fill: fill) { wrong += 1 }
                }
            }
            #expect(wrong == 0, "\(pattern.key)")
        }
    }
}

extension TileShape.Outline {
    fileprivate func contains(_ x: Double, _ y: Double) -> Bool {
        switch self {
        case let .rectangle(rx, ry, w, h): return x >= rx && x < rx + w && y >= ry && y < ry + h
        case let .ellipse(cx, cy, a, b): return (x - cx) * (x - cx) / (a * a) + (y - cy) * (y - cy) / (b * b) <= 1
        case let .polygon(v):
            var inside = false, j = v.count - 2
            for i in stride(from: 0, to: v.count, by: 2) {
                if (v[i + 1] > y) != (v[j + 1] > y), x < (v[j] - v[i]) * (y - v[i + 1]) / (v[j + 1] - v[i + 1]) + v[i] { inside.toggle() }
                j = i
            }
            return inside
        }
    }
}
