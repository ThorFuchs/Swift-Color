// SPDX-License-Identifier: Apache-2.0
// Writes a specimen sheet: the twelve gradients (SVG where exact, raster otherwise), the four
// meshes (raster fallback) and all 58 tiles, plus a CSS file. Usage: paint-consumer [out-dir]
import ColorKit
import Foundation
import Paint

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let catalog = try ColorCatalog.bundled()
let presets = try PaintPresets.bundled()
let tiles = try TileCatalog.bundled()
let paper = try catalog.named("white")  // a style layer would resolve color.semantic.paper


var defs = "", body = "", css = ""
var x = 0.0, y = 0.0
for g in presets.gradients {
    switch g.support(on: .svg) {
    case .exact, .approximate:
        defs += try g.svgGradient(id: "g-\(g.id)")
        body += "<rect x=\"\(x)\" y=\"\(y)\" width=\"120\" height=\"80\" fill=\"url(#g-\(g.id))\"/>"
    case .unsupported(let why):
        let raster = try g.raster(width: 120, height: 80)
        try raster.pam.write(to: out.appendingPathComponent("gradient-\(g.id).pam"))
        body += "<rect x=\"\(x)\" y=\"\(y)\" width=\"120\" height=\"80\" fill=\"none\" stroke=\"#999\"><title>\(why)</title></rect>"
    }
    css += ".gradient-\(g.id) { background-image: \(try g.cssGradient()); }\n"
    x += 130
    if x > 700 { x = 0; y += 90 }
}
for m in presets.meshes {
    let raster = try m.resolved(in: catalog, background: paper).raster(width: 120, height: 80)
    try raster.pam.write(to: out.appendingPathComponent("mesh-\(m.id).pam"))
}
let colors: [TileChannel: Color] = [.background: try catalog.color("color.ramp.slate.50"),
                                    .primary: try catalog.color("color.ramp.slate.700"),
                                    .secondary: try catalog.color("color.ramp.blue.500"),
                                    .tertiary: try catalog.color("color.ramp.amber.400")]
y += 100; x = 0
for (i, p) in tiles.patterns.enumerated() {
    defs += try p.svgPattern(id: "t\(i)", fill: TileFill(pattern: p.id, colors: colors, cellWidth: 16, anchorX: x, anchorY: y))
    body += "<rect x=\"\(x)\" y=\"\(y)\" width=\"60\" height=\"60\" fill=\"url(#t\(i))\"/>"
    x += 70
    if x > 700 { x = 0; y += 70 }
}
let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"800\" height=\"\(Int(y) + 80)\"><defs>\(defs)</defs>\(body)</svg>\n"
try Data(svg.utf8).write(to: out.appendingPathComponent("paint.svg"))
try Data(css.utf8).write(to: out.appendingPathComponent("paint.css"))
print("ok: \(presets.gradients.count) gradients, \(presets.meshes.count) meshes, \(tiles.patterns.count) tiles → \(out.path)")

// Render check inputs: each paint once as SVG or CSS in an HTML page, and once from the portable
// sampler as an 8-bit raster of the same box. Scripts/render-check.mjs compares them in Chromium.
let check = out.appendingPathComponent("render-check")
try FileManager.default.createDirectory(at: check, withIntermediateDirectories: true)
var cases: [[String: Any]] = []
var html = "<!doctype html><meta charset=utf-8><style>body{margin:0;background:#fff}div,svg{display:block}</style>\n"
@MainActor func add(_ id: String, _ markup: String, _ raster: PaintRaster, tolerance: Int, minMatch: Double,
                    minInterior: Double = 0.999) throws {
    html += "<div id=\"\(id)\" style=\"width:\(raster.width)px;height:\(raster.height)px\">\(markup)</div>\n"
    try raster.pam.write(to: check.appendingPathComponent("\(id).pam"))
    cases.append(["id": id, "tolerance": tolerance, "minMatch": minMatch, "minInterior": minInterior])
}
for g in presets.gradients {
    // Angular gradients are exact in CSS on square boxes only.
    let square = { if case .angular = g.geometry { true } else { false } }()
    let raster = try g.raster(width: square ? 80 : 120, height: 80)
    if case .unsupported = g.support(on: .svg) {} else {
        let svg = "<svg width=\"120\" height=\"80\"><defs>\(try g.svgGradient(id: "s-\(g.id)"))</defs>"
            + "<rect width=\"120\" height=\"80\" fill=\"url(#s-\(g.id))\"/></svg>"
        try add("svg-\(g.id)", svg, raster, tolerance: 3, minMatch: 0.999)
    }
    try add("css-\(g.id)", "<div style=\"width:\(raster.width)px;height:80px;background-image:\(try g.cssGradient())\"></div>",
            raster, tolerance: 3, minMatch: 0.98)
}
let fills: [(String, Double, Double, Double, Double)] = [("plain", 0, 0, 0, 0), ("offset", 0.25, 0.6, 5, 0),
                                                         ("quarter", 0.5, 0.125, 3, 90), ("oblique", 0.3, 0.7, -4, 30)]
for p in tiles.patterns {
    for (name, px, py, ax, rotation) in fills {
        let fill = TileFill(pattern: p.id, colors: colors, cellWidth: 16, cellHeight: 12, anchorX: ax, anchorY: ax / 2,
                            phaseX: px, phaseY: py, rotation: rotation)
        let id = "tile-\(p.id)-\(name)"
        // Drawn at 4× (256 px for a 64 px box) so that edge anti-aliasing covers few pixels.
        let svg = "<svg width=\"256\" height=\"256\" viewBox=\"0 0 64 64\"><defs>\(try p.svgPattern(id: "p-\(id)", fill: fill))</defs>"
            + "<rect width=\"64\" height=\"64\" fill=\"url(#p-\(id))\"/></svg>"
        // The reference averages 4×4 samples per pixel, like the browser's edge anti-aliasing.
        try add(id, svg, try p.raster(width: 256, height: 256, fill: fill, frame: PaintFrame(width: 64, height: 64), supersampling: 4),
                tolerance: 32, minMatch: 0.85, minInterior: 0.995)
        // 0.995: shapes that share an edge exactly (TIL-0047 crossings) leave a faint conflation
        // seam in Chromium's anti-aliasing; the sampler, like the donor, has no seam.
    }
}
try Data(html.utf8).write(to: check.appendingPathComponent("index.html"))
try JSONSerialization.data(withJSONObject: cases, options: [.prettyPrinted, .sortedKeys])
    .write(to: check.appendingPathComponent("cases.json"))
print("render check: \(cases.count) cases in \(check.path)")
