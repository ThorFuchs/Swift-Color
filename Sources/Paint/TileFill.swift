// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

/// A tile pattern bound to colours and a cell on the page.
///
/// Phase and rotation are part of the binding, not of the pattern, so two
/// adjacent shapes with the same binding continue one seamless pattern.
public struct TileFill: Hashable, Sendable, Codable {
    /// Pattern key or id from ``TileCatalog``.
    public var pattern: String
    /// Opaque colour per channel. Channels the pattern uses must be present.
    public var colors: [TileChannel: Color]
    /// Cell width and height in the consumer's user units (e.g. px).
    public var cellWidth: Double
    public var cellHeight: Double
    /// Pattern origin in user units.
    public var anchorX: Double
    public var anchorY: Double
    /// Phase shift in cell fractions, 0…1.
    public var phaseX: Double
    public var phaseY: Double
    /// Clockwise rotation in degrees (y-down space).
    public var rotation: Double

    public init(pattern: String, colors: [TileChannel: Color], cellWidth: Double, cellHeight: Double? = nil,
                anchorX: Double = 0, anchorY: Double = 0, phaseX: Double = 0, phaseY: Double = 0,
                rotation: Double = 0) {
        self.pattern = pattern; self.colors = colors
        self.cellWidth = cellWidth; self.cellHeight = cellHeight ?? cellWidth
        self.anchorX = anchorX; self.anchorY = anchorY
        self.phaseX = phaseX; self.phaseY = phaseY; self.rotation = rotation
    }
}

public enum TileSVGError: Error, Equatable, Sendable {
    case catalog(TileCatalogError)
    case invalidCell
    case invalidIdentifier(String)
    case outOfGamut(TileChannel)
}

extension TilePattern {
    /// The pattern as an SVG `<pattern>` element for a `<defs>` block,
    /// referenced as `fill="url(#id)"`.
    ///
    /// Shapes that cross the cell edge are repeated at the neighbouring
    /// integer offsets, because SVG clips each pattern tile. Colours are
    /// written as sRGB hex; a colour outside sRGB is an error, not clamped.
    public func svgPattern(id elementID: String, fill: TileFill) throws(TileSVGError) -> String {
        guard fill.cellWidth.isFinite, fill.cellHeight.isFinite, fill.cellWidth > 0, fill.cellHeight > 0
        else { throw .invalidCell }
        guard !elementID.isEmpty, elementID.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        else { throw .invalidIdentifier(elementID) }
        var hex: [TileChannel: String] = [:]
        for ch in channels {
            guard let color = fill.colors[ch] else { throw .catalog(.missingChannel(ch)) }
            do { hex[ch] = try color.hex() } catch { throw .outOfGamut(ch) }
        }
        let w = fill.cellWidth, h = fill.cellHeight
        func n(_ v: Double) -> String {
            let r = (v * 1e6).rounded() / 1e6
            return r == r.rounded() ? String(Int(r)) : String(r)
        }
        let px = fill.anchorX + fill.phaseX.truncatingRemainder(dividingBy: 1) * w
        let py = fill.anchorY + fill.phaseY.truncatingRemainder(dividingBy: 1) * h
        var transform = "translate(\(n(px)) \(n(py)))"
        if fill.rotation != 0 { transform += " rotate(\(n(fill.rotation)))" }
        var body = "<rect width=\"\(n(w))\" height=\"\(n(h))\" fill=\"\(hex[.background]!)\"/>"
        for op in operations {
            let b = op.primitive.bounds
            for dy in -1...1 {
                for dx in -1...1 {
                    let x0 = b.0 + Double(dx), x1 = b.2 + Double(dx)
                    let y0 = b.1 + Double(dy), y1 = b.3 + Double(dy)
                    guard x1 > 0, x0 < 1, y1 > 0, y0 < 1 else { continue }
                    let fillHex = hex[op.channel] ?? hex[.primary] ?? hex[.background]!
                    body += Self.svgShape(op.primitive, dx: Double(dx), dy: Double(dy), w: w, h: h,
                                          fill: fillHex, format: n)
                }
            }
        }
        return "<pattern id=\"\(elementID)\" patternUnits=\"userSpaceOnUse\" width=\"\(n(w))\" height=\"\(n(h))\" "
            + "patternTransform=\"\(transform)\">\(body)</pattern>"
    }

    private static func svgShape(_ p: TilePrimitive, dx: Double, dy: Double, w: Double, h: Double,
                                 fill: String, format n: (Double) -> String) -> String {
        switch p {
        case let .rectangle(x, y, rw, rh):
            return "<rect x=\"\(n((x + dx) * w))\" y=\"\(n((y + dy) * h))\" width=\"\(n(rw * w))\" "
                + "height=\"\(n(rh * h))\" fill=\"\(fill)\"/>"
        case let .circle(cx, cy, r):
            if w == h {
                return "<circle cx=\"\(n((cx + dx) * w))\" cy=\"\(n((cy + dy) * h))\" r=\"\(n(r * w))\" fill=\"\(fill)\"/>"
            }
            return "<ellipse cx=\"\(n((cx + dx) * w))\" cy=\"\(n((cy + dy) * h))\" rx=\"\(n(r * w))\" "
                + "ry=\"\(n(r * h))\" fill=\"\(fill)\"/>"
        case let .polygon(v):
            let points = stride(from: 0, to: v.count, by: 2)
                .map { "\(n((v[$0] + dx) * w)),\(n((v[$0 + 1] + dy) * h))" }.joined(separator: " ")
            return "<polygon points=\"\(points)\" fill-rule=\"evenodd\" fill=\"\(fill)\"/>"
        }
    }
}
