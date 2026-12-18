// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Why a generator could not produce a result.
public enum ColorGenerationError: Error, Equatable, Sendable {
    /// The amount must lie in 0…1.
    case invalidAmount(Double)
    /// The requested count is not allowed for this generator.
    case invalidCount(Int)
    /// The colour is achromatic, so it has no hue to rotate.
    case powerlessHue
}

/// Semantic colour generation, profile `perceptual.v1`.
///
/// Tints, shades and neutral mixes are straight lines in OKLab; hue rotation
/// and harmonies keep OKLCh lightness and chroma and turn the hue. Results are
/// ordinary colours and may lie outside a device gamut; map them explicitly
/// before output.
///
/// The recipe follows RHOE-Graphics COL1 Appendix C. Vague adjectives
/// ("lighten", "saturate", "vibrant") are deliberately absent.
public enum ColorGeneration {
    public static let profile = "perceptual.v1"

    /// White of the generation profile: OKLab (1, 0, 0).
    public static let generationWhite = Color.oklab(1, 0, 0)
    /// Black of the generation profile: OKLab (0, 0, 0).
    public static let generationBlack = Color.oklab(0, 0, 0)

    // MARK: - Single colour

    /// Moves `base` toward ``generationWhite`` by `amount` (0 = base, 1 = white).
    public static func tint(_ base: Color, amount: Double) throws(ColorGenerationError) -> Color {
        try mix(base, generationWhite, amount)
    }

    /// Moves `base` toward ``generationBlack`` by `amount` (0 = base, 1 = black).
    public static func shade(_ base: Color, amount: Double) throws(ColorGenerationError) -> Color {
        try mix(base, generationBlack, amount)
    }

    /// Moves `base` toward the neutral grey of the same OKLab lightness.
    public static func neutralize(_ base: Color, amount: Double) throws(ColorGenerationError) -> Color {
        let lab = base.components(in: .oklab)
        return try mix(base, .oklab(lab[0], 0, 0), amount)
    }

    /// Turns the OKLCh hue by `degrees`, keeping lightness and chroma.
    public static func rotateHue(_ base: Color, by degrees: Double) throws(ColorGenerationError) -> Color {
        guard !base.isAchromatic else { throw .powerlessHue }
        let lch = base.components(in: .oklch)
        return .oklch(lch[0], lch[1], normalizedHue(lch[2] + degrees))
    }

    // MARK: - Families

    /// `count` colours from `base` to white, both included.
    public static func tints(_ base: Color, count: Int) throws(ColorGenerationError) -> [Color] {
        try line(base, generationWhite, count: count)
    }

    /// `count` colours from `base` to black, both included.
    public static func shades(_ base: Color, count: Int) throws(ColorGenerationError) -> [Color] {
        try line(base, generationBlack, count: count)
    }

    /// `count` colours from `start` to `end` in OKLab, both included.
    public static func perceptualRamp(from start: Color, to end: Color, count: Int) throws(ColorGenerationError) -> [Color] {
        try line(start, end, count: count)
    }

    /// `count` colours with equal hue steps around the OKLCh circle, starting
    /// at `base`. Equal hue steps are not a guarantee of an accessible
    /// categorical palette.
    public static func hueRing(_ base: Color, count: Int) throws(ColorGenerationError) -> [Color] {
        guard count >= 2 else { throw .invalidCount(count) }
        return try offsets(base, (0..<count).map { 360 * Double($0) / Double(count) })
    }

    // MARK: - Harmonies (base first)

    public static func complementary(_ base: Color) throws(ColorGenerationError) -> [Color] {
        try offsets(base, [0, 180])
    }

    /// `base` with its neighbours at ±`spread` degrees, ordered by hue.
    public static func analogous(_ base: Color, spread: Double = 30) throws(ColorGenerationError) -> [Color] {
        try offsets(base, [-spread, 0, spread])
    }

    public static func splitComplementary(_ base: Color, spread: Double = 30) throws(ColorGenerationError) -> [Color] {
        try offsets(base, [0, 180 - spread, 180 + spread])
    }

    public static func triadic(_ base: Color) throws(ColorGenerationError) -> [Color] {
        try offsets(base, [0, 120, 240])
    }

    public static func square(_ base: Color) throws(ColorGenerationError) -> [Color] {
        try offsets(base, [0, 90, 180, 270])
    }

    /// Colours at arbitrary hue offsets from `base`, in the given order.
    public static func offsets(_ base: Color, _ degrees: [Double]) throws(ColorGenerationError) -> [Color] {
        var result: [Color] = []
        for d in degrees { result.append(d == 0 ? base : try rotateHue(base, by: d)) }
        return result
    }

    // MARK: - Palettes

    /// A diverging palette `left → center → right` with an odd `count ≥ 3`.
    /// The centre is given explicitly and appears once, in the middle.
    public static func diverging(_ left: Color, center: Color, _ right: Color,
                                 count: Int) throws(ColorGenerationError) -> [Color] {
        guard count >= 3, count % 2 == 1 else { throw .invalidCount(count) }
        let half = (count - 1) / 2 + 1
        let first = try line(left, center, count: half)
        let second = try line(center, right, count: half)
        return first + second.dropFirst()
    }

    // MARK: - Helpers

    static func normalizedHue(_ h: Double) -> Double {
        let r = h.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    private static func mix(_ a: Color, _ b: Color, _ t: Double) throws(ColorGenerationError) -> Color {
        guard t.isFinite, (0...1).contains(t) else { throw .invalidAmount(t) }
        if t == 0 { return a }
        if t == 1 { return b }
        let p = a.components(in: .oklab), q = b.components(in: .oklab)
        return .oklab(p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t)
    }

    private static func line(_ a: Color, _ b: Color, count: Int) throws(ColorGenerationError) -> [Color] {
        guard count >= 2 else { throw .invalidCount(count) }
        var result: [Color] = []
        for i in 0..<count { result.append(try mix(a, b, Double(i) / Double(count - 1))) }
        return result
    }
}
