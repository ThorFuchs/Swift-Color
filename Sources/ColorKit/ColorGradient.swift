// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A one-dimensional colour ramp: an explicit path through colour space,
/// parameterised over 0…1. Its spatial shape (linear, radial, …) belongs to
/// `Paint`.
///
/// Colour and opacity are interpolated premultiplied, so a stop with opacity 0
/// does not bleed its colour into the neighbours.
public struct ColorGradient: Hashable, Sendable, Codable {
    public struct Stop: Hashable, Sendable, Codable {
        public var color: Color
        /// Position in 0…1.
        public var location: Double
        /// Opacity in 0…1.
        public var opacity: Double

        public init(_ color: Color, at location: Double, opacity: Double = 1) {
            self.color = color; self.location = location; self.opacity = opacity
        }
    }

    /// Which way round the hue circle polar interpolation goes.
    public enum HuePath: String, Hashable, Sendable, Codable, CaseIterable {
        case shorter, longer, increasing, decreasing
    }

    /// The space in which neighbouring stops are mixed.
    public enum Interpolation: Hashable, Sendable, Codable {
        /// OKLab: perceptually even, the default.
        case oklab
        /// OKLCh with a hue path: keeps chroma, turns hue.
        case oklch(HuePath)
        /// Linear-light sRGB: physically correct light mixing.
        case linearSRGB
        /// Encoded sRGB: what most browsers and SVG renderers do by default.
        case srgb

        var space: ColorSpace {
            switch self {
            case .oklab: .oklab
            case .oklch: .oklch
            case .linearSRGB: .linearSRGB
            case .srgb: .srgb
            }
        }
    }

    /// What happens outside 0…1.
    public enum Spread: String, Hashable, Sendable, Codable, CaseIterable {
        case pad, `repeat`, reflect
    }

    public enum ValidationError: Error, Equatable, Sendable {
        case noStops
        case locationOutOfRange(Double)
        case opacityOutOfRange(Double)
        case locationsDecreasing
    }

    public let stops: [Stop]
    public let interpolation: Interpolation
    public let spread: Spread

    /// Stops must be ordered by location; equal locations make a hard edge and
    /// keep their order. Missing end stops are not invented: before the first
    /// and after the last stop the colour is held.
    public init(stops: [Stop], interpolation: Interpolation = .oklab,
                spread: Spread = .pad) throws(ValidationError) {
        guard !stops.isEmpty else { throw .noStops }
        for s in stops {
            guard s.location.isFinite, (0...1).contains(s.location) else { throw .locationOutOfRange(s.location) }
            guard s.opacity.isFinite, (0...1).contains(s.opacity) else { throw .opacityOutOfRange(s.opacity) }
        }
        guard zip(stops, stops.dropFirst()).allSatisfy({ $0.location <= $1.location }) else {
            throw .locationsDecreasing
        }
        self.stops = stops; self.interpolation = interpolation; self.spread = spread
    }

    /// A colour with its opacity.
    public struct Sample: Hashable, Sendable {
        public let color: Color
        public let opacity: Double
    }

    /// The colour at `position`; positions outside 0…1 follow ``spread``.
    public func sample(at position: Double) -> Sample {
        let t = folded(position)
        guard let upper = stops.firstIndex(where: { $0.location > t }) else {
            return Sample(color: stops[stops.count - 1].color, opacity: stops[stops.count - 1].opacity)
        }
        if upper == 0 { return Sample(color: stops[0].color, opacity: stops[0].opacity) }
        let a = stops[upper - 1], b = stops[upper]
        let f = (t - a.location) / (b.location - a.location)
        return mix(a, b, f)
    }

    /// `count` evenly spaced samples from 0 to 1, both included.
    public func samples(count: Int) -> [Sample] {
        precondition(count >= 2, "at least two samples")
        return (0..<count).map { sample(at: Double($0) / Double(count - 1)) }
    }

    private func folded(_ p: Double) -> Double {
        switch spread {
        case .pad: return min(1, max(0, p))
        case .repeat:
            let r = p - p.rounded(.down)
            return p > 0 && r == 0 ? 1 : r
        case .reflect:
            let r = abs(p).truncatingRemainder(dividingBy: 2)
            return r > 1 ? 2 - r : r
        }
    }

    private func mix(_ a: Stop, _ b: Stop, _ f: Double) -> Sample {
        if f == 0 || (a.color == b.color && a.opacity == b.opacity) {
            return Sample(color: a.color, opacity: a.opacity)
        }
        if f == 1 { return Sample(color: b.color, opacity: b.opacity) }
        let space = interpolation.space
        var p = a.color.components(in: space), q = b.color.components(in: space)
        let alpha = a.opacity + (b.opacity - a.opacity) * f
        var hue: Double?
        if case .oklch(let path) = interpolation {
            hue = Self.interpolateHue(a.color.isAchromatic ? nil : p[2],
                                      b.color.isAchromatic ? nil : q[2], f, path)
            p[2] = 0; q[2] = 0
        }
        var out = [0.0, 0.0, 0.0]
        let channels = hue == nil ? 0..<3 : 0..<2
        for i in channels {
            let pa = p[i] * a.opacity, qb = q[i] * b.opacity
            let premultiplied = pa + (qb - pa) * f
            out[i] = alpha > 0 ? premultiplied / alpha : p[i] + (q[i] - p[i]) * f
        }
        if let hue { out[2] = hue }
        return Sample(color: Color(space, components: out), opacity: alpha)
    }

    static func interpolateHue(_ h1: Double?, _ h2: Double?, _ f: Double, _ path: HuePath) -> Double {
        guard var a = h1 else { return h2 ?? 0 }
        guard var b = h2 else { return a }
        switch path {
        case .shorter:
            if b - a > 180 { a += 360 } else if b - a < -180 { b += 360 }
        case .longer:
            if 0 < b - a && b - a < 180 { a += 360 } else if -180 < b - a && b - a <= 0 { b += 360 }
        case .increasing:
            if b < a { b += 360 }
        case .decreasing:
            if a < b { a += 360 }
        }
        return ColorGeneration.normalizedHue(a + (b - a) * f)
    }
}
