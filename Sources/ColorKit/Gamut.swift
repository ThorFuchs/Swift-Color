// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A colour could not be encoded for a device space without changing it.
public struct GamutError: Error, Equatable, Sendable {
    public let space: ColorSpace
    /// The unclipped coordinates in `space`.
    public let components: [Double]
}

/// How to bring an out-of-gamut colour into a device gamut. Mapping changes
/// the colour, so it is always requested explicitly.
public enum GamutMapping: String, Sendable, CaseIterable, Codable {
    /// Clamp each channel to 0…1. Fast, but can shift hue.
    case clip
    /// Reduce OKLCh chroma at constant lightness and hue until the colour fits,
    /// following the CSS Color 4 gamut mapping algorithm.
    case reduceChroma = "reduce-chroma"
}

extension Color {
    /// Tolerance for floating-point round-off when testing a gamut. Not a
    /// gamut mapping: a colour 1e-9 outside the cube is treated as inside.
    static let gamutTolerance = 1e-9

    /// Whether the colour can be shown in the bounded space `space`.
    /// Unbounded spaces (Lab, OKLab, XYZ) contain every colour.
    public func isInGamut(of space: ColorSpace) -> Bool {
        guard space.isBounded else { return true }
        let rgb = space.fromReference(reference).array
        return rgb.allSatisfy { $0 >= -Self.gamutTolerance && $0 <= 1 + Self.gamutTolerance }
    }

    /// The coordinates for device output in `space`. Fails with a
    /// ``GamutError`` if the colour lies outside the gamut; never clamps
    /// silently.
    public func encoded(in space: ColorSpace) throws(GamutError) -> [Double] {
        let c = components(in: space)
        guard space.isBounded else { return c }
        guard isInGamut(of: space) else { throw GamutError(space: space, components: c) }
        return c.map { min(1, max(0, $0)) }
    }

    /// The colour brought into the gamut of `space` by the given policy.
    /// Returns `self` if it is already inside.
    public func mapped(into space: ColorSpace, using policy: GamutMapping) -> Color {
        guard space.isBounded, !isInGamut(of: space) else { return self }
        switch policy {
        case .clip: return clipped(into: space)
        case .reduceChroma: return chromaReduced(into: space)
        }
    }

    private func clipped(into space: ColorSpace) -> Color {
        Color(space, components: components(in: space).map { min(1, max(0, $0)) })
    }

    /// CSS Color 4, §13.2 "binary search gamut mapping with local MINDE".
    private func chromaReduced(into space: ColorSpace) -> Color {
        let jnd = 0.02, epsilon = 0.0001
        let lch = components(in: .oklch)
        if lch[0] >= 1 { return .white }
        if lch[0] <= 0 { return .black }
        var current = self
        var clipped = current.clipped(into: space)
        if ColorDifference.deltaEOK(clipped, current) < jnd { return clipped }
        var low = 0.0, high = lch[1], lowInGamut = true
        while high - low > epsilon {
            let chroma = (low + high) / 2
            current = .oklch(lch[0], chroma, lch[2])
            if lowInGamut && current.isInGamut(of: space) {
                low = chroma
                continue
            }
            clipped = current.clipped(into: space)
            let e = ColorDifference.deltaEOK(clipped, current)
            if e < jnd {
                if jnd - e < epsilon { return clipped }
                lowInGamut = false
                low = chroma
            } else {
                high = chroma
            }
        }
        return clipped
    }
}
