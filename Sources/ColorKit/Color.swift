// SPDX-License-Identifier: Apache-2.0
import Foundation

/// One colorimetric colour.
///
/// A `Color` has no alpha: opacity belongs to painting and compositing
/// (see `Paint`), not to the colour itself. It is stored in the XYZ-D50
/// reference space, so sRGB, Display P3, Lab or OKLCh are only different ways
/// to write the same value. A colour may lie outside a device gamut; that is
/// only checked when it is encoded for that device.
///
/// Equality compares the stored reference coordinates exactly. Use
/// ``ColorDifference`` for "looks the same".
public struct Color: Hashable, Sendable, Codable {
    /// XYZ relative to D50, Y of the white = 1.
    public let x: Double
    public let y: Double
    public let z: Double

    /// A colour from XYZ-D50 coordinates.
    public init(xyzD50 x: Double, _ y: Double, _ z: Double) {
        precondition(x.isFinite && y.isFinite && z.isFinite, "colour coordinates must be finite")
        self.x = x; self.y = y; self.z = z
    }

    init(reference v: Vector3) { self.init(xyzD50: v.x, v.y, v.z) }

    var reference: Vector3 { Vector3(x, y, z) }

    /// A colour written in `space`. Coordinates outside the space's gamut are
    /// allowed; hue is in degrees.
    public init(_ space: ColorSpace, _ c0: Double, _ c1: Double, _ c2: Double) {
        self.init(reference: space.toReference(Vector3(c0, c1, c2)))
    }

    /// A colour written in `space` with exactly three components.
    public init(_ space: ColorSpace, components: [Double]) {
        precondition(components.count == 3, "a colour has three components")
        self.init(space, components[0], components[1], components[2])
    }

    /// The colour's coordinates in `space`. They may lie outside the gamut of
    /// a bounded space; use ``encoded(in:)`` for device output.
    public func components(in space: ColorSpace) -> [Double] {
        space.fromReference(reference).array
    }

    public static func srgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(.srgb, red, green, blue)
    }

    public static func oklch(_ lightness: Double, _ chroma: Double, _ hue: Double) -> Color {
        Color(.oklch, lightness, chroma, hue)
    }

    public static func oklab(_ lightness: Double, _ a: Double, _ b: Double) -> Color {
        Color(.oklab, lightness, a, b)
    }

    /// The reference white (D50 white, which is sRGB white).
    public static let white = Color(reference: ColorReference.d50)
    /// Black, all coordinates zero.
    public static let black = Color(xyzD50: 0, 0, 0)

    /// Whether the colour has no meaningful hue in OKLCh.
    public var isAchromatic: Bool {
        components(in: .oklch)[1] < ColorSpace.okLabAchromatic
    }
}

extension Color: CustomStringConvertible {
    public var description: String {
        let c = components(in: .oklch)
        return String(format: "oklch(%.4f %.4f %.2f)", c[0], c[1], c[2])
    }
}
