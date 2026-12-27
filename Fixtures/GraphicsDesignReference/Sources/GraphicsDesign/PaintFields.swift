// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Portable, finite, y-down logical-pixel rectangle.
public struct PaintFrame: Equatable, Sendable {
    public let origin: PaintPoint
    public let size: PaintSize
    public init(x: Double = 0, y: Double = 0, width: Double, height: Double) throws {
        guard [x,y,width,height].allSatisfy(\.isFinite),
              abs(x) <= 1e6, abs(y) <= 1e6,
              (1e-6...1e6).contains(width), (1e-6...1e6).contains(height)
        else { throw PaintError.invalidBinding("field frame") }
        origin = .init(x: x, y: y); size = .init(width: width, height: height)
    }
    public func normalized(_ p: PaintPoint) throws -> PaintPoint {
        guard p.x.isFinite, p.y.isFinite, abs(p.x) <= 2e6, abs(p.y) <= 2e6
        else { throw PaintError.invalidSamplePosition }
        return .init(x: (p.x-origin.x)/size.width, y: (p.y-origin.y)/size.height)
    }
}

extension GradientPreset {
    /// Normalized geometry box; pad outside ramp. Angular zero points right,
    /// increases clockwise; exact center uses stop 0.
    public func color(at p: PaintPoint, in frame: PaintFrame) throws -> SRGBColor {
        let q = try frame.normalized(p)
        let t: Double
        switch geometry {
        case .linear(let a, let b):
            let dx = b.x-a.x, dy = b.y-a.y
            t = ((q.x-a.x)*dx+(q.y-a.y)*dy)/(dx*dx+dy*dy)
        case .radial(let c, let a, let b):
            t = (hypot(q.x-c.x,q.y-c.y)-a)/(b-a)
        case .angular(let c, let a, let b):
            let dx = q.x-c.x, dy = q.y-c.y
            if dx == 0 && dy == 0 { t = 0 }
            else {
                let angle = atan2(dy,dx)*180/Double.pi
                let turn = (angle-a).truncatingRemainder(dividingBy: 360)
                t = (turn < 0 ? turn+360 : turn)/(b-a)
            }
        }
        guard t.isFinite else { throw PaintError.invalidSamplePosition }
        return try sample(at: min(1,max(0,t)))
    }
}

extension TilePrimitive {
    /// Closed primitive boundary; later operations win. Even-odd polygon.
    func contains(_ p: PaintPoint) -> Bool {
        switch self {
        case .rectangle(let o,let s):
            return p.x >= o.x && p.x <= o.x+s.width && p.y >= o.y && p.y <= o.y+s.height
        case .circle(let c,let r):
            let dx = p.x-c.x, dy = p.y-c.y
            return dx*dx+dy*dy <= r*r
        case .polygon(let vertices):
            var inside = false
            for i in vertices.indices {
                let a = vertices[i], b = vertices[(i+1)%vertices.count]
                let cross = (b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x)
                if cross == 0 && p.x >= min(a.x,b.x) && p.x <= max(a.x,b.x)
                    && p.y >= min(a.y,b.y) && p.y <= max(a.y,b.y) { return true }
                if (a.y > p.y) != (b.y > p.y),
                   p.x < (b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x { inside.toggle() }
            }
            return inside
        }
    }
}

extension ResolvedTilePaint {
    /// Inverse rotation, anisotropic scale, phase and half-open repeat cell.
    public func channel(at p: PaintPoint) throws -> TileChannel {
        guard p.x.isFinite, p.y.isFinite, abs(p.x) <= 2e6, abs(p.y) <= 2e6
        else { throw PaintError.invalidSamplePosition }
        let theta = rotationDegrees * Double.pi / 180
        let c: Double, s: Double
        switch rotationDegrees {
        case 0: (c,s) = (1,0)
        case 90: (c,s) = (0,1)
        case 180: (c,s) = (-1,0)
        case 270: (c,s) = (0,-1)
        default: (c,s) = (cos(theta),sin(theta))
        }
        let dx = p.x-anchorPx.x, dy = p.y-anchorPx.y
        let u = (c*dx+s*dy)/cellPx.width+phaseCycles.x
        let v = (-s*dx+c*dy)/cellPx.height+phaseCycles.y
        guard u.isFinite,v.isFinite,abs(u)<=1e9,abs(v)<=1e9
        else { throw PaintError.invalidSamplePosition }
        let q = PaintPoint(x:u-floor(u),y:v-floor(v))
        for op in preset.operations.reversed() {
            for j in -2...2 {
                for i in -2...2 {
                    if op.primitive.contains(.init(x:q.x-Double(i), y:q.y-Double(j))) {
                        return op.channel
                    }
                }
            }
        }
        return .background
    }
    public func color(at p: PaintPoint) throws -> SRGBColor {
        color(for: try channel(at:p))
    }
}

extension MeshGrid {
    /// Non-SwiftUI preview: straight triangles, NW-SE diagonals,
    /// premultiplied encoded sRGB. Does not honor smoothsColors.
    public func triangulatedPreview(at p: PaintPoint) throws -> SRGBColor {
        guard p.x.isFinite,p.y.isFinite else { throw PaintError.invalidSamplePosition }
        guard (0...1).contains(p.x),(0...1).contains(p.y) else { return background }
        for i in [0,1,3,4] {
            for ids in [[i,i+1,i+4],[i,i+4,i+3]] {
                let a=points[ids[0]], b=points[ids[1]], c=points[ids[2]]
                let det=(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
                let u=((p.x-a.x)*(c.y-a.y)-(p.y-a.y)*(c.x-a.x))/det
                let v=((b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x))/det
                let w=1-u-v
                if min(u,min(v,w)) >= -1e-12 {
                    let ws=[max(0,w),max(0,u),max(0,v)]
                    let sum=ws.reduce(0,+)
                    let cs=ids.map { colors[$0] }
                    var alpha=0.0
                    var rgb=[0.0,0.0,0.0]
                    for j in 0..<3 {
                        let weight=ws[j]/sum*cs[j].alpha
                        alpha += weight
                        for k in 0..<3 { rgb[k] += weight*cs[j].components[k] }
                    }
                    func component(_ k:Int)->Double {
                        alpha>0 ? min(1,max(0,rgb[k]/alpha)) : 0
                    }
                    return try SRGBColor(red:component(0),green:component(1),blue:component(2),alpha:min(1,max(0,alpha)))
                }
            }
        }
        throw PaintError.invalidSamplePosition
    }
}

public struct SketchCubic: Equatable, Sendable {
    public let start, control1, control2, end: PaintPoint
}

public enum SketchGeometry {
    /// One path per pass. Bounds apply to centerline, not ink.
    /// Caller restricts this effect to permitted decorative roles.
    public static func strokes(vertices:[PaintPoint],style:SketchStyle) throws -> [[SketchCubic]] {
        guard (2...4096).contains(vertices.count),
              vertices.allSatisfy({$0.x.isFinite && $0.y.isFinite && abs($0.x)<=1e6 && abs($0.y)<=1e6}),
              style.preserveVertices, style.seed>0, (1...4).contains(style.passes),
              style.spreadPx.isFinite, (0...4).contains(style.spreadPx),
              (0...1).contains(style.roughness), (0...1).contains(style.bowing)
        else { throw PaintError.invalidBinding("sketch geometry") }
        var state=style.seed
        func draw()->Double {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Double(state)/4294967296.0*2-1
        }
        let limit=style.spreadPx*style.roughness
        var result:[[SketchCubic]]=[]
        for _ in 0..<style.passes {
            var path:[SketchCubic]=[]
            for i in 1..<vertices.count {
                let a=vertices[i-1],b=vertices[i]
                let dx=b.x-a.x,dy=b.y-a.y,len=hypot(dx,dy)
                guard len>0 else { throw PaintError.invalidBinding("sketch segment") }
                let nx = -dy/len, ny=dx/len
                let bow=draw()*style.bowing
                let d1=limit*(bow+(1-style.bowing)*draw())
                let d2=limit*(bow+(1-style.bowing)*draw())
                path.append(.init(start:a,control1:.init(x:a.x+dx/3+nx*d1,y:a.y+dy/3+ny*d1),
                                  control2:.init(x:a.x+2*dx/3+nx*d2,y:a.y+2*dy/3+ny*d2),end:b))
            }
            result.append(path)
        }
        return result
    }
}
