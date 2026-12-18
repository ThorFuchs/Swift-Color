// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The fixed colorimetric reference of Swift-Color.
///
/// Every colour is stored as relative CIE XYZ (CIE 1931 2° observer) adapted
/// to the D50 white with Y = 1. All white points, primaries and the Bradford
/// cone matrix are written as the exact fractions of the source documents;
/// the conversion matrices are derived from them at load time rather than
/// copied as rounded decimals.
///
/// Sources: W3C CSS Color 4 §10 (white points, sRGB and Display P3 primaries,
/// sRGB transfer function, OKLab matrices) and ICC Technical Note 02-2003
/// (Bradford). The D50 connection space follows the colour reference
/// decision of 28 September 2026 in RHOE-Graphics.
public enum ColorReference {
    /// Identifier of the reference profile.
    public static let identifier = "xyz-d50.bradford.v1"

    static func white(x: Double, y: Double) -> Vector3 { Vector3(x / y, 1, (1 - x - y) / y) }

    /// D50 white, xy = (0.3457, 0.3585).
    static let d50 = white(x: 3457.0 / 10000, y: 3585.0 / 10000)
    /// D65 white, xy = (0.3127, 0.3290).
    static let d65 = white(x: 3127.0 / 10000, y: 3290.0 / 10000)

    static let bradford = Matrix3(( 8951.0 / 10000,  2664.0 / 10000, -1614.0 / 10000),
                                  (-7502.0 / 10000, 17135.0 / 10000,   367.0 / 10000),
                                  (  389.0 / 10000,  -685.0 / 10000, 10296.0 / 10000))

    /// Chromatic adaptation from `source` white to `destination` white.
    static func adaptation(from source: Vector3, to destination: Vector3) -> Matrix3 {
        let ratio = (bradford * destination) / (bradford * source)
        return bradford.inverse * Matrix3.diagonal(ratio) * bradford
    }

    static let d65ToD50 = adaptation(from: d65, to: d50)
    static let d50ToD65 = d65ToD50.inverse

    /// Linear RGB → XYZ for the given xy primaries and white.
    static func rgbToXYZ(red: (Double, Double), green: (Double, Double),
                         blue: (Double, Double), white: Vector3) -> Matrix3 {
        let p = Matrix3(columns: Self.white(x: red.0, y: red.1),
                        Self.white(x: green.0, y: green.1),
                        Self.white(x: blue.0, y: blue.1))
        let scale = p.inverse * white
        return p * Matrix3.diagonal(scale)
    }

    static let srgbToXYZD65 = rgbToXYZ(red: (64.0 / 100, 33.0 / 100), green: (30.0 / 100, 60.0 / 100),
                                       blue: (15.0 / 100, 6.0 / 100), white: d65)
    static let displayP3ToXYZD65 = rgbToXYZ(red: (68.0 / 100, 32.0 / 100), green: (265.0 / 1000, 69.0 / 100),
                                            blue: (15.0 / 100, 6.0 / 100), white: d65)

    static let srgbToD50 = d65ToD50 * srgbToXYZD65
    static let d50ToSRGB = srgbToD50.inverse
    static let displayP3ToD50 = d65ToD50 * displayP3ToXYZD65
    static let d50ToDisplayP3 = displayP3ToD50.inverse

    // OKLab (Björn Ottosson), matrices as published in CSS Color 4, relative to XYZ-D65.
    static let xyzD65ToLMS = Matrix3((0.8190224379967030, 0.3619062600528904, -0.1288737815209879),
                                     (0.0329836539323885, 0.9292868615863434,  0.0361446663506424),
                                     (0.0481771893596242, 0.2642395317527308,  0.6335478284694309))
    static let lmsToOKLab = Matrix3((0.2104542683093140,  0.7936177747023054, -0.0040720430116193),
                                    (1.9779985324311684, -2.4285922420485799,  0.4505937096174110),
                                    (0.0259040424655478,  0.7827717124575296, -0.8086757549230774))
    static let lmsToXYZD65 = xyzD65ToLMS.inverse
    static let okLabToLMS = lmsToOKLab.inverse

    // CIELAB constants, exact fractions.
    static let labEpsilon = 216.0 / 24389
    static let labKappa = 24389.0 / 27

    /// sRGB transfer function, decode (encoded → linear), sign-extended.
    static func srgbDecode(_ u: Double) -> Double {
        let a = abs(u)
        let l = a <= 809.0 / 20000 ? a / (323.0 / 25) : pow((a + 11.0 / 200) / (211.0 / 200), 12.0 / 5)
        return u < 0 ? -l : l
    }

    /// sRGB transfer function, encode (linear → encoded), sign-extended.
    static func srgbEncode(_ l: Double) -> Double {
        let a = abs(l)
        let u = a <= 7827.0 / 2_500_000 ? a * (323.0 / 25) : (211.0 / 200) * pow(a, 5.0 / 12) - 11.0 / 200
        return l < 0 ? -u : u
    }
}
