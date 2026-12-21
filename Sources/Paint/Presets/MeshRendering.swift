// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation

extension ResolvedMesh {
    /// The portable preview colour at a point of the normalized box: each cell split into two
    /// straight triangles along its NW–SE diagonal, barycentric weights, premultiplied encoded
    /// sRGB. Outside the box it is the background. It ignores ``smoothsColors``; renderers with
    /// native mesh gradients (SwiftUI `MeshGradient`) draw smoother patches.
    public func previewColor(at p: PaintPoint) -> RGBColor {
        let bg = background.srgbEncoded
        guard p.x.isFinite, p.y.isFinite, (0...1).contains(p.x), (0...1).contains(p.y) else { return bg }
        for i in [0, 1, 3, 4] {
            for ids in [[i, i + 1, i + 4], [i, i + 4, i + 3]] {
                let a = points[ids[0]], b = points[ids[1]], c = points[ids[2]]
                let det = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                let u = ((p.x - a.x) * (c.y - a.y) - (p.y - a.y) * (c.x - a.x)) / det
                let v = ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)) / det
                let w = 1 - u - v
                guard min(u, min(v, w)) >= -1e-12 else { continue }
                let weights = [max(0, w), max(0, u), max(0, v)]
                let sum = weights.reduce(0, +)
                var alpha = 0.0, rgb = [0.0, 0.0, 0.0]
                for j in 0..<3 {
                    let c = colors[ids[j]].srgbEncoded
                    let weight = weights[j] / sum * c.alpha
                    alpha += weight
                    rgb[0] += weight * c.red; rgb[1] += weight * c.green; rgb[2] += weight * c.blue
                }
                func channel(_ k: Int) -> Double { alpha > 0 ? min(1, max(0, rgb[k] / alpha)) : 0 }
                return RGBColor(red: channel(0), green: channel(1), blue: channel(2), alpha: min(1, max(0, alpha)))
            }
        }
        return bg
    }
}

/// An 8-bit RGBA image in row-major order, top row first, non-premultiplied sRGB.
public struct PaintRaster: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    /// Samples `color` at every pixel centre of a `width` × `height` raster of `frame`. With
    /// `supersampling` n > 1 each pixel averages an n × n grid (premultiplied), which
    /// approximates the area coverage that anti-aliasing renderers draw at edges.
    public init(width: Int, height: Int, frame: PaintFrame? = nil, supersampling: Int = 1,
                color: (_ x: Double, _ y: Double) -> RGBColor) throws(PaintRenderError) {
        guard width > 0, height > 0, width * height <= 16_777_216, (1...16).contains(supersampling) else {
            throw .invalidSize
        }
        let frame = frame ?? PaintFrame(width: Double(width), height: Double(height))
        let n = supersampling
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            for col in 0..<width {
                var acc = [0.0, 0.0, 0.0, 0.0]
                for sy in 0..<n {
                    for sx in 0..<n {
                        let x = frame.x + (Double(col) + (Double(sx) + 0.5) / Double(n)) / Double(width) * frame.width
                        let y = frame.y + (Double(row) + (Double(sy) + 0.5) / Double(n)) / Double(height) * frame.height
                        let c = color(x, y)
                        acc[0] += c.red * c.alpha; acc[1] += c.green * c.alpha; acc[2] += c.blue * c.alpha
                        acc[3] += c.alpha
                    }
                }
                let a = acc[3] / Double(n * n)
                let rgba = a > 0 ? [acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3], a] : [0, 0, 0, 0]
                let o = (row * width + col) * 4
                for (k, v) in rgba.enumerated() { bytes[o + k] = UInt8((min(1, max(0, v)) * 255).rounded()) }
            }
        }
        self.width = width; self.height = height; self.rgba = bytes
    }

    /// A binary PAM (`P7`, `RGB_ALPHA`) file; any image tool converts it to PNG.
    public var pam: Data {
        var d = Data("P7\nWIDTH \(width)\nHEIGHT \(height)\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n".utf8)
        d.append(contentsOf: rgba)
        return d
    }
}

extension ResolvedMesh {
    /// The bounded raster fallback for targets without mesh gradients.
    public func raster(width: Int, height: Int, supersampling: Int = 1) throws(PaintRenderError) -> PaintRaster {
        try PaintRaster(width: width, height: height, frame: PaintFrame(width: 1, height: 1),
                        supersampling: supersampling) { x, y in
            previewColor(at: PaintPoint(x: x, y: y))
        }
    }
}

extension GradientPreset {
    /// The bounded raster fallback, for example for angular gradients in SVG.
    public func raster(width: Int, height: Int, supersampling: Int = 1) throws(PaintRenderError) -> PaintRaster {
        let frame = PaintFrame(width: Double(width), height: Double(height))
        return try PaintRaster(width: width, height: height, frame: frame, supersampling: supersampling) { x, y in
            color(atX: x, y: y, in: frame)
        }
    }
}

// MARK: - Target support

/// A drawing target for resolved paint.
public enum PaintTarget: String, Hashable, Sendable, CaseIterable {
    /// SVG 1.1 `<linearGradient>`, `<radialGradient>` and `<pattern>`.
    case svg
    /// CSS Images 4 gradient functions.
    case css
    /// SwiftUI on macOS 15, iOS 18 and visionOS 2 (`LinearGradient`, `EllipticalGradient`,
    /// `AngularGradient`, `MeshGradient`).
    case swiftUI
    /// ``PaintRaster``: the portable sampler, everywhere.
    case raster
}

/// How exactly a target reproduces a paint.
public enum PaintSupport: Hashable, Sendable {
    /// Same geometry and interpolation; colours may round to 8 bits.
    case exact
    /// Drawable, with the stated deviation.
    case approximate(String)
    /// The target cannot draw it; use the stated fallback.
    case unsupported(String)
}

extension GradientPreset {
    public func support(on target: PaintTarget) -> PaintSupport {
        let alphaVaries = Set(stops.map(\.color.alpha)).count > 1
        switch (target, geometry) {
        case (.raster, _): return .exact
        case (.svg, .angular): return .unsupported("no conic gradient in SVG; embed raster(width:height:)")
        case (.svg, _):
            return alphaVaries ? .approximate("SVG interpolates opacity separately; extra stops bound the error") : .exact
        case (.css, .linear):
            return (try? cssGradient()) != nil ? .exact : .unsupported("not a corner or edge axis; use SVG")
        case (.css, .radial): return .exact
        case (.css, .angular), (.swiftUI, .angular):
            return .approximate("angles are measured in the drawn box, not the normalized box; exact on squares")
        case (.swiftUI, _):
            return alphaVaries ? .approximate("SwiftUI interpolation of differing opacities is not specified") : .exact
        }
    }
}

extension MeshPreset {
    public func support(on target: PaintTarget) -> PaintSupport {
        switch target {
        case .swiftUI: return .approximate("MeshGradient patch interpolation is the renderer's (profile pending)")
        case .raster: return .approximate("straight triangles; smoothsColors is ignored")
        case .svg, .css: return .unsupported("no mesh gradient; embed ResolvedMesh.raster(width:height:)")
        }
    }
}
