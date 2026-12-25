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

extension TileFill {
    /// A pattern in the shades of one colour, for a chart, a map or a diagram that has one colour per category.
    ///
    /// The shapes take `color`, further channels the shades between it and the ground.
    /// - Parameters:
    ///   - page: What the drawing stands on. The ground is a pale tint of `color` on it.
    ///   - ground: The ground itself, in place of that tint.
    ///   - cellWidth: Half the preview size of the pattern without a value. The height follows from ``TilePattern/cellAspect``.
    public init(_ pattern: TilePattern, color: RGBColor, page: RGBColor, ground: RGBColor? = nil, cellWidth: Double? = nil) {
        func mix(_ share: Double, _ base: RGBColor) -> RGBColor {
            func part(_ a: Double, _ b: Double) -> Double { b + (a - b) * share }
            return RGBColor(red: part(color.red, base.red), green: part(color.green, base.green), blue: part(color.blue, base.blue))
        }
        let ground = ground ?? mix(0.3, page), width = cellWidth ?? pattern.previewCellPoints / 2
        let shades: [TileChannel: RGBColor] = [.background: ground, .primary: color, .secondary: mix(0.65, ground), .tertiary: mix(0.35, ground)]
        self.init(pattern: pattern.key, colors: shades.filter { pattern.channels.contains($0.key) }.mapValues { Color($0) },
                  cellWidth: width, cellHeight: width * pattern.cellAspect)
    }
}

/// One shape of a cell in the user units of a ``TileFill``, for renderers without SVG.
public struct TileShape: Hashable, Sendable {
    /// Its geometry, y down.
    public enum Outline: Hashable, Sendable {
        case rectangle(x: Double, y: Double, width: Double, height: Double)
        case ellipse(centerX: Double, centerY: Double, radiusX: Double, radiusY: Double)
        /// Corners as x, y, x, y, …; inside by the even-odd rule.
        case polygon([Double])
    }
    public let channel: TileChannel
    public let outline: Outline
}

public enum TileSVGError: Error, Equatable, Sendable {
    case catalog(TileCatalogError)
    case invalidCell
    case invalidIdentifier(String)
    case outOfGamut(TileChannel)
}

extension TilePattern {
    /// The shapes of one cell from (0, 0) to (`width`, `height`), in drawing order, above the ground.
    ///
    /// A shape that crosses an edge comes again at the opposite one, so a renderer clips to the cell and repeats it.
    /// Anchor, phase and rotation of a ``TileFill`` are left to the renderer.
    public func shapes(width: Double, height: Double) -> [TileShape] {
        operations.flatMap { operation -> [TileShape] in
            let b = operation.primitive.bounds
            return (-1...1).flatMap { dy in (-1...1).map { (Double($0), Double(dy)) } }.compactMap { dx, dy in
                guard b.2 + dx > 0, b.0 + dx < 1, b.3 + dy > 0, b.1 + dy < 1 else { return nil }
                let outline: TileShape.Outline = switch operation.primitive {
                case let .rectangle(x, y, w, h): .rectangle(x: (x + dx) * width, y: (y + dy) * height, width: w * width, height: h * height)
                case let .circle(x, y, r): .ellipse(centerX: (x + dx) * width, centerY: (y + dy) * height, radiusX: r * width, radiusY: r * height)
                case let .polygon(v): .polygon(v.indices.map { $0 % 2 == 0 ? (v[$0] + dx) * width : (v[$0] + dy) * height })
                }
                return TileShape(channel: operation.channel, outline: outline)
            }
        }
    }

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
