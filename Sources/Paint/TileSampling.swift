// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

extension TileFill {
    /// A fill from the cell-phase convention of RHOE-Graphics and Swift-Graphics-Design
    /// (`TileBinding`): the phase is in cycles of the rotated cell and is *subtracted*, so the
    /// point at `anchor` shows cell coordinate `phase`.
    ///
    /// Swift-Color keeps its own convention: the phase moves the pattern origin along the page
    /// axes, before the rotation. This converter folds the legacy phase into the anchor and
    /// returns phase 0, so both describe the same pixels. Convert at the import boundary only.
    public static func fromCellPhase(
        pattern: String, colors: [TileChannel: Color], cellWidth: Double, cellHeight: Double? = nil,
        anchorX: Double = 0, anchorY: Double = 0, phaseCyclesX: Double, phaseCyclesY: Double, rotation: Double = 0
    ) -> TileFill {
        let h = cellHeight ?? cellWidth
        let u = phaseCyclesX - phaseCyclesX.rounded(.down), v = phaseCyclesY - phaseCyclesY.rounded(.down)
        let (c, s) = TileFill.cosSin(rotation)
        return TileFill(pattern: pattern, colors: colors, cellWidth: cellWidth, cellHeight: h,
                        anchorX: anchorX - c * cellWidth * u + s * h * v,
                        anchorY: anchorY - s * cellWidth * u - c * h * v,
                        rotation: rotation)
    }

    /// Exact cosine and sine for multiples of 90°, so axis-aligned fills stay seamless.
    static func cosSin(_ degrees: Double) -> (Double, Double) {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        switch r < 0 ? r + 360 : r {
        case 0: return (1, 0)
        case 90: return (0, 1)
        case 180: return (-1, 0)
        case 270: return (0, -1)
        default:
            let t = degrees * .pi / 180
            return (cos(t), sin(t))
        }
    }

    /// The pattern origin in user space: anchor plus phase along the page axes.
    public var origin: (x: Double, y: Double) {
        (anchorX + phaseX.truncatingRemainder(dividingBy: 1) * cellWidth,
         anchorY + phaseY.truncatingRemainder(dividingBy: 1) * cellHeight)
    }

    /// The point (`x`, `y`) in normalized cell coordinates, before wrapping.
    public func cellCoordinates(x: Double, y: Double) -> (u: Double, v: Double) {
        let o = origin
        let dx = x - o.x, dy = y - o.y
        let (c, s) = TileFill.cosSin(rotation)
        return ((c * dx + s * dy) / cellWidth, (-s * dx + c * dy) / cellHeight)
    }
}

extension TilePrimitive {
    /// Closed boundary; polygons use the even-odd rule.
    func contains(_ x: Double, _ y: Double) -> Bool {
        switch self {
        case let .rectangle(rx, ry, w, h): return x >= rx && x <= rx + w && y >= ry && y <= ry + h
        case let .circle(cx, cy, r): return (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r
        case let .polygon(v):
            var inside = false
            let n = v.count / 2
            for i in 0..<n {
                let ax = v[2 * i], ay = v[2 * i + 1], bx = v[2 * ((i + 1) % n)], by = v[2 * ((i + 1) % n) + 1]
                let cross = (bx - ax) * (y - ay) - (by - ay) * (x - ax)
                if cross == 0, x >= min(ax, bx), x <= max(ax, bx), y >= min(ay, by), y <= max(ay, by) { return true }
                if (ay > y) != (by > y), x < (bx - ax) * (y - ay) / (by - ay) + ax { inside.toggle() }
            }
            return inside
        }
    }
}

extension TilePattern {
    /// The channel that paints user-space point (`x`, `y`) under `fill`: the last operation that
    /// covers the point in the repeated cell, else the background. Shapes that cross the cell edge
    /// continue into the neighbouring cells, which makes every pattern seamless.
    public func channel(atX x: Double, y: Double, fill: TileFill) -> TileChannel {
        let (u, v) = fill.cellCoordinates(x: x, y: y)
        guard u.isFinite, v.isFinite else { return .background }
        let qx = u - u.rounded(.down), qy = v - v.rounded(.down)
        for op in operations.reversed() {
            let b = op.primitive.bounds
            for j in -2...2 {
                let py = qy - Double(j)
                guard py >= b.1, py <= b.3 else { continue }
                for i in -2...2 where op.primitive.contains(qx - Double(i), py) { return op.channel }
            }
        }
        return .background
    }

    /// The colour at user-space point (`x`, `y`); `nil` if the fill lacks that channel's colour.
    public func color(atX x: Double, y: Double, fill: TileFill) -> Color? {
        let ch = channel(atX: x, y: y, fill: fill)
        return fill.colors[ch] ?? (ch == .background ? nil : fill.colors[.primary])
    }

    /// The bounded raster fallback, in encoded sRGB; fails for colours outside sRGB.
    public func raster(width: Int, height: Int, fill: TileFill, frame: PaintFrame? = nil,
                       supersampling: Int = 1) throws(PaintRenderError) -> PaintRaster {
        var failure = false
        let raster = try PaintRaster(width: width, height: height, frame: frame, supersampling: supersampling) { x, y in
            guard let c = color(atX: x, y: y, fill: fill), let rgb = try? RGBColor(c) else {
                failure = true
                return RGBColor(red: 0, green: 0, blue: 0, alpha: 0)
            }
            return rgb
        }
        guard !failure else { throw .unsupported(.raster, "a channel colour is missing or outside sRGB") }
        return raster
    }
}
