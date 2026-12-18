// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Named colour-difference and contrast metrics. None of them changes
/// `Color` equality.
public enum ColorDifference {
    /// Euclidean distance in OKLab. About 0.02 is a just-noticeable difference.
    public static func deltaEOK(_ a: Color, _ b: Color) -> Double {
        let p = a.components(in: .oklab), q = b.components(in: .oklab)
        let d0 = p[0] - q[0], d1 = p[1] - q[1], d2 = p[2] - q[2]
        return (d0 * d0 + d1 * d1 + d2 * d2).squareRoot()
    }

    /// CIEDE2000 on CIELAB (D50), with kL = kC = kH = 1.
    public static func deltaE2000(_ a: Color, _ b: Color) -> Double {
        let p = a.components(in: .lab), q = b.components(in: .lab)
        let (l1, a1, b1) = (p[0], p[1], p[2]), (l2, a2, b2) = (q[0], q[1], q[2])
        let rad = Double.pi / 180
        let c1 = (a1 * a1 + b1 * b1).squareRoot(), c2 = (a2 * a2 + b2 * b2).squareRoot()
        let cMean = (c1 + c2) / 2
        let c7 = pow(cMean, 7)
        let g = 0.5 * (1 - (c7 / (c7 + pow(25, 7))).squareRoot())
        let a1p = (1 + g) * a1, a2p = (1 + g) * a2
        let c1p = (a1p * a1p + b1 * b1).squareRoot(), c2p = (a2p * a2p + b2 * b2).squareRoot()
        func hue(_ b: Double, _ a: Double) -> Double {
            if a == 0 && b == 0 { return 0 }
            let h = atan2(b, a) / rad
            return h < 0 ? h + 360 : h
        }
        let h1p = hue(b1, a1p), h2p = hue(b2, a2p)
        let dLp = l2 - l1, dCp = c2p - c1p
        var dhp = 0.0
        if c1p * c2p != 0 {
            dhp = h2p - h1p
            if dhp > 180 { dhp -= 360 } else if dhp < -180 { dhp += 360 }
        }
        let dHp = 2 * (c1p * c2p).squareRoot() * sin(dhp * rad / 2)
        let lMean = (l1 + l2) / 2, cpMean = (c1p + c2p) / 2
        var hpMean = h1p + h2p
        if c1p * c2p != 0 {
            if abs(h1p - h2p) <= 180 { hpMean /= 2 }
            else if h1p + h2p < 360 { hpMean = (hpMean + 360) / 2 }
            else { hpMean = (hpMean - 360) / 2 }
        }
        let t = 1 - 0.17 * cos((hpMean - 30) * rad) + 0.24 * cos(2 * hpMean * rad)
            + 0.32 * cos((3 * hpMean + 6) * rad) - 0.20 * cos((4 * hpMean - 63) * rad)
        let dTheta = 30 * exp(-pow((hpMean - 275) / 25, 2))
        let cp7 = pow(cpMean, 7)
        let rc = 2 * (cp7 / (cp7 + pow(25, 7))).squareRoot()
        let l50 = (lMean - 50) * (lMean - 50)
        let sl = 1 + 0.015 * l50 / (20 + l50).squareRoot()
        let sc = 1 + 0.045 * cpMean
        let sh = 1 + 0.015 * cpMean * t
        let rt = -sin(2 * dTheta * rad) * rc
        let tl = dLp / sl, tc = dCp / sc, th = dHp / sh
        return (tl * tl + tc * tc + th * th + rt * tc * th).squareRoot()
    }

    /// Relative luminance as used by WCAG 2: Y of XYZ-D65, white = 1.
    public static func relativeLuminance(_ c: Color) -> Double {
        c.components(in: .xyzD65)[1]
    }

    /// WCAG 2 contrast ratio, 1…21. Symmetric in its arguments.
    public static func contrastRatio(_ a: Color, _ b: Color) -> Double {
        let la = max(0, relativeLuminance(a)), lb = max(0, relativeLuminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
