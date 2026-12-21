// SPDX-License-Identifier: Apache-2.0
// Samples the donor implementation at fixed inputs and prints JSON. Every number is printed with
// Swift's shortest round-trip form, so the fixture holds the donor's exact Double results.
import Foundation
import GraphicsDesign

func rgba(_ c: SRGBColor) -> [Double] { c.components + [c.alpha] }

let paint = try PaintCatalog.bundled()
let design = try DesignCatalog.bundled()
var out: [String: Any] = [:]

// Gradients: the 1-D ramp at 101 positions and the spatial colour on a 7×5 frame grid.
let positions = (0...100).map { Double($0) / 100 }
let frame = try PaintFrame(x: 10, y: 20, width: 300, height: 120)
var gradients: [String: Any] = [:]
for id in paint.gradientIDs {
    let g = try paint.gradient(id)
    var spatial: [[Double]] = []
    for j in 0...4 {
        for i in 0...6 {
            let p = PaintPoint(x: 10 + 300 * Double(i) / 6 + 0.25, y: 20 + 120 * Double(j) / 4 + 0.25)
            spatial.append([p.x, p.y] + rgba(try g.color(at: p, in: frame)))
        }
    }
    gradients[id] = [
        "stops": g.stops.map { [$0.position] + rgba($0.color) },
        "ramp": try positions.map { rgba(try g.sample(at: $0)) },
        "spatial": spatial,
    ]
}
out["gradients"] = gradients
out["frame"] = [10, 20, 300, 120]

// Meshes: points, colours, and the triangulated preview on a 21×21 grid of the unit box.
let white = try design.color("color.semantic.paper")
var meshes: [String: Any] = [:]
for id in paint.meshIDs {
    let m = try paint.mesh(id).grid
    var preview: [[Double]] = []
    for j in 0...20 { for i in 0...20 {
        let p = PaintPoint(x: Double(i) / 20, y: Double(j) / 20)
        preview.append(rgba(try m.triangulatedPreview(at: p)))
    } }
    meshes[id] = [
        "points": m.points.map { [$0.x, $0.y] },
        "colors": m.colorReferences,
        "background": rgba(m.background),
        "preview": preview,
    ]
}
out["meshes"] = meshes
out["paper"] = rgba(white)
var seeded: [String: Any] = [:]
for seed: UInt32 in [1, 7, 1729, 4_000_000_000] {
    let palette = ["color.ramp.violet.600", "color.ramp.blue.400", "color.ramp.teal.300", "color.ramp.rose.400", "color.ramp.amber.200"]
    let m = try paint.seededMesh(seed: seed, palette: palette, centerJitter: 0.15)
    seeded[String(seed)] = ["points": m.points.map { [$0.x, $0.y] }, "colors": m.colorReferences]
}
out["seeded"] = seeded

// Tiles: channel per sample point for every preset under four bindings.
let bindings: [(String, PaintSize, PaintPoint, PaintPoint, Double)] = [
    ("plain", .init(width: 16, height: 16), .init(x: 0, y: 0), .init(x: 0, y: 0), 0),
    ("phase", .init(width: 24, height: 18), .init(x: 3, y: -5), .init(x: 0.25, y: 0.6), 0),
    ("quarter", .init(width: 20, height: 20), .init(x: 7, y: 2), .init(x: 0.5, y: 0.125), 90),
    ("oblique", .init(width: 22, height: 14), .init(x: -4, y: 9), .init(x: 0.3, y: 0.7), 30),
]
let samplePoints: [[Double]] = {
    var points: [[Double]] = []
    var state: UInt32 = 2463534242
    func next() -> Double { state ^= state << 13; state ^= state >> 17; state ^= state << 5; return Double(state) / 4294967296.0 }
    for _ in 0..<200 { points.append([next() * 160 - 40, next() * 160 - 40]) }
    return points
}()
var tiles: [String: Any] = [:]
let channels = ["color.named.white", "color.named.black", "color.named.red", "color.named.blue"]
for t in paint.tilePresets {
    var perBinding: [String: Any] = [:]
    for (name, cell, anchor, phase, rotation) in bindings {
        let resolved = try paint.resolve(tile: TileBinding(preset: t.id, channels: channels, cellPx: cell,
                                                           anchorPx: anchor, phaseCycles: phase, rotationDegrees: rotation))
        perBinding[name] = try samplePoints.map { try resolved.channel(at: PaintPoint(x: $0[0], y: $0[1])).rawValue }
    }
    tiles[t.id] = perBinding
}
out["tiles"] = tiles
out["tileBindings"] = bindings.map { ["name": $0.0, "cell": [$0.1.width, $0.1.height], "anchor": [$0.2.x, $0.2.y],
                                      "phaseCycles": [$0.3.x, $0.3.y], "rotation": $0.4] }
out["tilePoints"] = samplePoints
out["source"] = "Swift-Graphics-Design f37d13760d7980f4716add0dc89656b4e5244676 (PaintCatalog, DesignCatalog)"

let data = try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
FileHandle.standardOutput.write(data)
FileHandle.standardOutput.write(Data("\n".utf8))
