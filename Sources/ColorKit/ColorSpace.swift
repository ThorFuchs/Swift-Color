// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A coordinate system in which a ``Color`` can be written down.
///
/// A colour space is not a colour: it only says how three numbers are to be
/// read. Every space converts through the XYZ-D50 reference
/// (``ColorReference``).
public enum ColorSpace: String, CaseIterable, Hashable, Sendable, Codable {
    /// sRGB, encoded with the sRGB transfer function. Channels 0…1.
    case srgb
    /// Linear-light sRGB. Channels 0…1.
    case linearSRGB = "srgb-linear"
    /// Display P3, encoded with the sRGB transfer function. Channels 0…1.
    case displayP3 = "display-p3"
    /// Linear-light Display P3. Channels 0…1.
    case linearDisplayP3 = "display-p3-linear"
    /// CIE XYZ relative to D50, the reference space.
    case xyzD50 = "xyz-d50"
    /// CIE XYZ relative to D65 (Bradford adaptation).
    case xyzD65 = "xyz-d65"
    /// CIELAB relative to D50. L 0…100.
    case lab
    /// CIELCh, the polar form of ``lab``. Hue in degrees.
    case lch
    /// OKLab. L 0…1.
    case oklab
    /// OKLCh, the polar form of ``oklab``. Hue in degrees.
    case oklch

    /// Names of the three channels.
    public var channelNames: [String] {
        switch self {
        case .srgb, .linearSRGB, .displayP3, .linearDisplayP3: ["r", "g", "b"]
        case .xyzD50, .xyzD65: ["x", "y", "z"]
        case .lab, .oklab: ["l", "a", "b"]
        case .lch, .oklch: ["l", "c", "h"]
        }
    }

    /// Whether the space describes a device gamut (an RGB cube).
    /// Only these spaces can be out of gamut.
    public var isBounded: Bool {
        switch self {
        case .srgb, .linearSRGB, .displayP3, .linearDisplayP3: true
        default: false
        }
    }

    /// Whether the third channel is a hue angle.
    public var isPolar: Bool { self == .lch || self == .oklch }

    func toReference(_ c: Vector3) -> Vector3 {
        switch self {
        case .xyzD50: c
        case .xyzD65: ColorReference.d65ToD50 * c
        case .linearSRGB: ColorReference.srgbToD50 * c
        case .srgb: ColorReference.srgbToD50 * c.map(ColorReference.srgbDecode)
        case .linearDisplayP3: ColorReference.displayP3ToD50 * c
        case .displayP3: ColorReference.displayP3ToD50 * c.map(ColorReference.srgbDecode)
        case .lab: Self.labToXYZ(c)
        case .lch: Self.labToXYZ(Self.fromPolar(c))
        case .oklab: Self.okLabToXYZ(c)
        case .oklch: Self.okLabToXYZ(Self.fromPolar(c))
        }
    }

    func fromReference(_ xyz: Vector3) -> Vector3 {
        switch self {
        case .xyzD50: xyz
        case .xyzD65: ColorReference.d50ToD65 * xyz
        case .linearSRGB: ColorReference.d50ToSRGB * xyz
        case .srgb: (ColorReference.d50ToSRGB * xyz).map(ColorReference.srgbEncode)
        case .linearDisplayP3: ColorReference.d50ToDisplayP3 * xyz
        case .displayP3: (ColorReference.d50ToDisplayP3 * xyz).map(ColorReference.srgbEncode)
        case .lab: Self.xyzToLab(xyz)
        case .lch: Self.toPolar(Self.xyzToLab(xyz), achromaticBelow: Self.labAchromatic)
        case .oklab: Self.xyzToOKLab(xyz)
        case .oklch: Self.toPolar(Self.xyzToOKLab(xyz), achromaticBelow: Self.okLabAchromatic)
        }
    }

    // MARK: - Lab

    private static func xyzToLab(_ xyz: Vector3) -> Vector3 {
        let r = xyz / ColorReference.d50
        func f(_ t: Double) -> Double {
            t > ColorReference.labEpsilon ? cbrt(t) : (ColorReference.labKappa * t + 16) / 116
        }
        let fx = f(r.x), fy = f(r.y), fz = f(r.z)
        return Vector3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    private static func labToXYZ(_ lab: Vector3) -> Vector3 {
        let e = ColorReference.labEpsilon, k = ColorReference.labKappa
        let fy = (lab.x + 16) / 116
        let fx = lab.y / 500 + fy
        let fz = fy - lab.z / 200
        let x = fx * fx * fx > e ? fx * fx * fx : (116 * fx - 16) / k
        let y = lab.x > k * e ? fy * fy * fy : lab.x / k
        let z = fz * fz * fz > e ? fz * fz * fz : (116 * fz - 16) / k
        return Vector3(x * ColorReference.d50.x, y * ColorReference.d50.y, z * ColorReference.d50.z)
    }

    // MARK: - OKLab

    private static func xyzToOKLab(_ xyz: Vector3) -> Vector3 {
        let lms = ColorReference.xyzD65ToLMS * (ColorReference.d50ToD65 * xyz)
        return ColorReference.lmsToOKLab * lms.map(cbrt)
    }

    private static func okLabToXYZ(_ lab: Vector3) -> Vector3 {
        let lms = (ColorReference.okLabToLMS * lab).map { $0 * $0 * $0 }
        return ColorReference.d65ToD50 * (ColorReference.lmsToXYZD65 * lms)
    }

    // MARK: - Polar

    /// Below this chroma the hue is powerless (undefined) and reported as 0.
    static let okLabAchromatic = 1e-6
    static let labAchromatic = 1e-4

    static func toPolar(_ c: Vector3, achromaticBelow limit: Double) -> Vector3 {
        let chroma = (c.y * c.y + c.z * c.z).squareRoot()
        guard chroma >= limit else { return Vector3(c.x, chroma, 0) }
        var hue = atan2(c.z, c.y) * 180 / .pi
        if hue < 0 { hue += 360 }
        return Vector3(c.x, chroma, hue)
    }

    static func fromPolar(_ c: Vector3) -> Vector3 {
        let h = c.z * .pi / 180
        return Vector3(c.x, c.y * cos(h), c.y * sin(h))
    }
}
