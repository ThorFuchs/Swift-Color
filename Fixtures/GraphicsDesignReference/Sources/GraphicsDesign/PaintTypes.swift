// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Errors at the resource and selector boundary. Not renderer diagnostics.
public enum PaintError: Error, Equatable, Sendable {
    case invalidResource(String)
    case unknownPreset(String, String)
    case invalidBinding(String)
    case invalidSelector(String)
    case invalidSamplePosition
}

public struct PaintPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct PaintSize: Equatable, Sendable {
    public let width: Double
    public let height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

public enum TileChannel: Int, CaseIterable, Sendable {
    case background = 0, primary, secondary, tertiary
}

public enum TilePrimitive: Equatable, Sendable {
    case rectangle(origin: PaintPoint, size: PaintSize)
    case circle(center: PaintPoint, radius: Double)
    /// Captured even-odd polygon, not an inferred analytic curve.
    case polygon(vertices: [PaintPoint])
}

public struct TileOperation: Equatable, Sendable {
    public let channel: TileChannel
    public let primitive: TilePrimitive
}

/// Ordered geometry in a normalized half-open repeat cell. Historical preview
/// size is in points, not logical px. No automatic metric conversion on lookup.
public struct TilePreset: Equatable, Sendable {
    public let id: String
    public let key: String
    public let family: String
    public let label: String
    public let tier: String
    public let previewCellPoints: PaintSize
    public let operations: [TileOperation]
    public let accessibilityCandidate: Bool
}

public struct TileBinding: Equatable, Sendable {
    public let preset: String
    /// Exactly four color-token paths, in TileChannel order.
    public let channels: [String]
    public let cellPx: PaintSize
    public let anchorPx: PaintPoint
    public let phaseCycles: PaintPoint
    public let rotationDegrees: Double

    /// A request, not yet validated. Resolve using PaintCatalog before use.
    public init(preset: String, channels: [String], cellPx: PaintSize,
                anchorPx: PaintPoint = .init(x: 0, y: 0),
                phaseCycles: PaintPoint = .init(x: 0, y: 0),
                rotationDegrees: Double = 0) {
        self.preset = preset; self.channels = channels; self.cellPx = cellPx
        self.anchorPx = anchorPx; self.phaseCycles = phaseCycles
        self.rotationDegrees = rotationDegrees
    }
}

public struct ResolvedTilePaint: Equatable, Sendable {
    public let preset: TilePreset
    public let channels: [SRGBColor]
    public let cellPx: PaintSize
    public let anchorPx: PaintPoint
    /// Canonical phase in [0,1). Rotation is clockwise in y-down space.
    public let phaseCycles: PaintPoint
    public let rotationDegrees: Double
    public func color(for channel: TileChannel) -> SRGBColor { channels[channel.rawValue] }
}

public struct PaintGradientStop: Equatable, Sendable {
    public let position: Double
    public let color: SRGBColor
}

public enum GradientGeometry: Equatable, Sendable {
    /// Positions and radii in normalized geometry-box coordinates, y-down.
    case linear(start: PaintPoint, end: PaintPoint)
    case radial(center: PaintPoint, startRadius: Double, endRadius: Double)
    case angular(center: PaintPoint, startDegrees: Double, endDegrees: Double)
}

public enum GradientSpread: String, Sendable { case pad }
public enum GradientInterpolation: String, Sendable {
    case premultipliedEncodedSRGB = "srgb-premultiplied"
}

public struct GradientPreset: Equatable, Sendable {
    public let id: String
    public let tokenPath: String
    public let stops: [PaintGradientStop]
    public let geometry: GradientGeometry
    public let spread: GradientSpread
    public let interpolation: GradientInterpolation

    /// Samples only the one-dimensional ramp. Spatial mapping and rendering
    /// belong to an adapter. At a repeated stop, the last authored stop wins.
    public func sample(at position: Double) throws -> SRGBColor {
        guard position.isFinite, (0...1).contains(position) else {
            throw PaintError.invalidSamplePosition
        }
        let lower = stops.lastIndex(where: { $0.position <= position }) ?? 0
        let a = stops[lower]
        if position == a.position || lower == stops.count - 1 { return a.color }
        let b = stops[lower + 1]
        let t = (position - a.position) / (b.position - a.position)
        let alpha = a.color.alpha * (1 - t) + b.color.alpha * t
        func mix(_ i: Int) -> Double {
            guard alpha > 0 else { return 0 }
            let v = (a.color.components[i] * a.color.alpha * (1-t)
                   + b.color.components[i] * b.color.alpha * t) / alpha
            return min(1, max(0, v))
        }
        return try SRGBColor(red: mix(0), green: mix(1), blue: mix(2),
                             alpha: min(1, max(0, alpha)))
    }
}

public struct MeshGeneration: Equatable, Sendable {
    public let seed: UInt32
    public let centerJitter: Double
    public let palette: [String]
    public var algorithm: String { "xorshift32-v1" }
}

public struct MeshGrid: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let points: [PaintPoint]
    public let colorReferences: [String]
    public let colors: [SRGBColor]
    public let background: SRGBColor
    public let smoothsColors: Bool
    public let generation: MeshGeneration?
    /// No portable patch interpolation is admitted by this model.
    public var interpolationProfile: String { "renderer-profile-pending" }
}

public struct MeshPreset: Equatable, Sendable {
    public let id: String
    public let grid: MeshGrid
}

public enum DrawingStyleID: String, CaseIterable, Sendable {
    case precise
    case sketchLight = "sketch-light"
    case sketchNotebook = "sketch-notebook"
}
public enum SketchFillStyle: String, Sendable { case solid, hachure }
public struct SketchStyle: Equatable, Sendable {
    public let roughness: Double
    public let bowing: Double
    public let spreadPx: Double
    public let passes: Int
    public let preserveVertices: Bool
    public let seed: UInt32
    public let fillStyle: SketchFillStyle
}
public enum DrawingStyle: Equatable, Sendable {
    case precise
    case sketch(SketchStyle)
}

public enum PaintFallback: String, Sendable {
    case strict
    case allowBoundedRasterPaint
}

public enum PaintSelector: Equatable, Sendable {
    case solid(color: String)
    case gradient(preset: String)
    case mesh(preset: String)
    case tile(TileBinding)
}

public struct PaintRequest: Equatable, Sendable {
    public let paint: PaintSelector
    public let drawingStyle: DrawingStyleID
    public let fallback: PaintFallback
    public let opacity: Double
    public init(paint: PaintSelector, drawingStyle: DrawingStyleID = .precise,
                fallback: PaintFallback = .strict, opacity: Double = 1) {
        self.paint = paint; self.drawingStyle = drawingStyle
        self.fallback = fallback; self.opacity = opacity
    }
}

public enum ResolvedPaint: Equatable, Sendable {
    case solid(SRGBColor)
    case gradient(GradientPreset)
    case mesh(MeshPreset)
    case tile(ResolvedTilePaint)
}

/// A closed, resolved value; no resources need to be fetched by a renderer.
/// A fallback policy is permission, not a proof of renderer support.
public struct ResolvedPaintRequest: Equatable, Sendable {
    public let paint: ResolvedPaint
    public let drawingStyle: DrawingStyle
    public let fallback: PaintFallback
    public let opacity: Double
}
