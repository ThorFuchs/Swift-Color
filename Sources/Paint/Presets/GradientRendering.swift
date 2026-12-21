// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

/// A rectangle in user space (for example CSS px), y down.
public struct PaintFrame: Hashable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double = 0, y: Double = 0, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    /// `p` in the frame's normalized box.
    public func normalized(x px: Double, y py: Double) -> PaintPoint {
        PaintPoint(x: (px - x) / width, y: (py - y) / height)
    }
}

extension GradientPreset {
    /// The ramp colour at `position` (clamped to 0…1).
    ///
    /// Interpolates encoded sRGB with premultiplied alpha, so a transparent stop does not bleed
    /// its colour. At a repeated position the last authored stop wins. This is the reference
    /// for every target adapter.
    public func sample(at position: Double) -> RGBColor {
        let t = position.isFinite ? min(1, max(0, position)) : 0
        let lower = stops.lastIndex(where: { $0.position <= t }) ?? 0
        let a = stops[lower]
        let ca = a.color.srgbEncoded
        if t == a.position || lower == stops.count - 1 { return ca }
        let b = stops[lower + 1], cb = b.color.srgbEncoded
        let f = (t - a.position) / (b.position - a.position)
        let alpha = ca.alpha * (1 - f) + cb.alpha * f
        func mix(_ x: Double, _ y: Double) -> Double {
            guard alpha > 0 else { return 0 }
            return min(1, max(0, (x * ca.alpha * (1 - f) + y * cb.alpha * f) / alpha))
        }
        return RGBColor(red: mix(ca.red, cb.red), green: mix(ca.green, cb.green), blue: mix(ca.blue, cb.blue),
                        alpha: min(1, max(0, alpha)))
    }

    /// The ramp position of a point in the normalized geometry box, before spread.
    public func position(at p: PaintPoint) -> Double {
        switch geometry {
        case .linear(let a, let b):
            let dx = b.x - a.x, dy = b.y - a.y
            return ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)
        case .radial(let c, let r0, let r1):
            return (hypot(p.x - c.x, p.y - c.y) - r0) / (r1 - r0)
        case .angular(let c, let a0, let a1):
            let dx = p.x - c.x, dy = p.y - c.y
            if dx == 0 && dy == 0 { return 0 }
            let turn = (atan2(dy, dx) * 180 / .pi - a0).truncatingRemainder(dividingBy: 360)
            return (turn < 0 ? turn + 360 : turn) / (a1 - a0)
        }
    }

    /// The colour at user-space point (`x`, `y`) of a shape whose bounding box is `frame`.
    /// Geometry is laid out in the normalized box, as SVG `objectBoundingBox` does.
    public func color(atX x: Double, y: Double, in frame: PaintFrame) -> RGBColor {
        let t = position(at: frame.normalized(x: x, y: y))
        switch spread {
        case .pad: return sample(at: t)
        case .repeat: return sample(at: t - t.rounded(.down))
        case .reflect:
            let r = abs(t).truncatingRemainder(dividingBy: 2)
            return sample(at: r > 1 ? 2 - r : r)
        }
    }

    /// Stops for a target that interpolates colour and opacity separately (SVG). Where two
    /// neighbouring stops differ in alpha, `segments` intermediate stops are inserted from
    /// ``sample(at:)`` so the result follows premultiplied interpolation within 1/segments.
    public func straightAlphaStops(segments: Int = 16) -> [(position: Double, color: RGBColor)] {
        var out: [(Double, RGBColor)] = []
        for (i, s) in stops.enumerated() {
            out.append((s.position, s.color.srgbEncoded))
            guard i + 1 < stops.count else { break }
            let n = stops[i + 1]
            guard s.color.alpha != n.color.alpha, n.position > s.position, segments > 1 else { continue }
            for k in 1..<segments {
                let t = s.position + (n.position - s.position) * Double(k) / Double(segments)
                out.append((t, sample(at: t)))
            }
        }
        return out
    }

    // MARK: SVG

    /// An SVG 1.1 gradient element for a `<defs>` block (`fill="url(#id)"`), in
    /// `objectBoundingBox` units. Linear and radial presets are exact; angular presets have no
    /// SVG element and throw ``PaintRenderError/unsupported(_:_:)``.
    public func svgGradient(id elementID: String) throws(PaintRenderError) -> String {
        guard !elementID.isEmpty, elementID.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            throw .invalidIdentifier(elementID)
        }
        let spreadMethod = spread == .pad ? "" : " spreadMethod=\"\(spread.rawValue)\""
        let body = straightAlphaStops().map { s in
            let opacity = s.color.alpha == 1 ? "" : " stop-opacity=\"\(PaintNumber.svg(s.color.alpha))\""
            return "<stop offset=\"\(PaintNumber.svg(s.position))\" stop-color=\"\(s.color.hex6)\"\(opacity)/>"
        }.joined()
        let n = PaintNumber.svg
        switch geometry {
        case .linear(let a, let b):
            return "<linearGradient id=\"\(elementID)\" x1=\"\(n(a.x))\" y1=\"\(n(a.y))\" x2=\"\(n(b.x))\" y2=\"\(n(b.y))\"\(spreadMethod)>"
                + body + "</linearGradient>"
        case .radial(let c, let r0, let r1):
            let focal = r0 == 0 ? "" : " fr=\"\(n(r0))\""
            return "<radialGradient id=\"\(elementID)\" cx=\"\(n(c.x))\" cy=\"\(n(c.y))\" r=\"\(n(r1))\"\(focal)\(spreadMethod)>"
                + body + "</radialGradient>"
        case .angular:
            throw .unsupported(.svg, "SVG has no conic gradient; use the raster fallback or CSS conic-gradient")
        }
    }

    // MARK: CSS

    /// A CSS Images 4 `background-image` value. Linear presets from corner to corner or edge to
    /// edge and all radial presets are exact; angular presets are exact on square boxes.
    public func cssGradient() throws(PaintRenderError) -> String {
        guard spread == .pad else { throw .unsupported(.css, "CSS gradients only pad; use repeating-* by hand") }
        func stopList(_ positions: (Stop) -> Double) -> String {
            stops.map { s in "\(s.color.srgbEncoded.css) \(PaintNumber.css(positions(s) * 100))%" }.joined(separator: ", ")
        }
        switch geometry {
        case .linear(let a, let b):
            // CSS draws a keyword direction through the box centre so that the 0% and 100% lines
            // touch the opposite sides or corners: exact for full axes and full diagonals.
            let edge: String?
            switch (a.x, a.y, b.x, b.y) {
            case (0, let y0, 1, let y1) where y0 == y1: edge = "right"
            case (1, let y0, 0, let y1) where y0 == y1: edge = "left"
            case (let x0, 0, let x1, 1) where x0 == x1: edge = "bottom"
            case (let x0, 1, let x1, 0) where x0 == x1: edge = "top"
            case (0, 0, 1, 1): edge = "bottom right"
            case (1, 1, 0, 0): edge = "top left"
            case (1, 0, 0, 1): edge = "bottom left"
            case (0, 1, 1, 0): edge = "top right"
            default: edge = nil
            }
            guard let to = edge else {
                throw .unsupported(.css, "only full-axis and corner-to-corner linear gradients map exactly to CSS")
            }
            return "linear-gradient(to \(to), \(stopList(\.position)))"
        case .radial(let c, let r0, let r1):
            let shape = "ellipse \(PaintNumber.css(r1 * 100))% \(PaintNumber.css(r1 * 100))% at "
                + "\(PaintNumber.css(c.x * 100))% \(PaintNumber.css(c.y * 100))%"
            return "radial-gradient(\(shape), \(stopList { (r0 + $0.position * (r1 - r0)) / r1 }))"
        case .angular(let c, let a0, _):
            return "conic-gradient(from \(PaintNumber.css(a0 + 90))deg at \(PaintNumber.css(c.x * 100))% "
                + "\(PaintNumber.css(c.y * 100))%, \(stopList(\.position)))"
        }
    }
}

/// A render target could not draw a paint as specified.
public enum PaintRenderError: Error, Hashable, Sendable, CustomStringConvertible {
    case unsupported(PaintTarget, String)
    case invalidIdentifier(String)
    case invalidSize

    public var description: String {
        switch self {
        case .unsupported(let t, let why): "\(t.rawValue): \(why)"
        case .invalidIdentifier(let id): "\(id) is not a valid element id"
        case .invalidSize: "raster size must be positive"
        }
    }
}

enum PaintNumber {
    static func svg(_ v: Double) -> String {
        let r = (v * 1e6).rounded() / 1e6
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
    static func css(_ v: Double) -> String { svg(v) }
}

extension ColorValue {
    /// Encoded sRGB with alpha; validated for every preset stop at load time.
    var srgbEncoded: RGBColor { (try? rgbColor()) ?? RGBColor(red: 0, green: 0, blue: 0, alpha: alpha) }
}

extension RGBColor {
    var hex6: String {
        "#" + [red, green, blue].map { v in
            let s = String(Int((min(1, max(0, v)) * 255).rounded()), radix: 16)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }
    var css: String {
        guard alpha != 1 else { return hex6 }
        let channels = [red, green, blue].map { String(Int((min(1, max(0, $0)) * 255).rounded())) }
        return "rgb(\(channels.joined(separator: " ")) / \(PaintNumber.css(alpha)))"
    }
}
