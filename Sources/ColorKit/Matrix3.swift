// SPDX-License-Identifier: Apache-2.0

/// A 3×3 matrix, row major. Internal helper for colour conversion.
struct Matrix3: Sendable, Equatable {
    var m: (Double, Double, Double, Double, Double, Double, Double, Double, Double)

    init(_ r0: (Double, Double, Double), _ r1: (Double, Double, Double), _ r2: (Double, Double, Double)) {
        m = (r0.0, r0.1, r0.2, r1.0, r1.1, r1.2, r2.0, r2.1, r2.2)
    }

    /// Columns given as vectors.
    init(columns c0: Vector3, _ c1: Vector3, _ c2: Vector3) {
        self.init((c0.x, c1.x, c2.x), (c0.y, c1.y, c2.y), (c0.z, c1.z, c2.z))
    }

    static func diagonal(_ v: Vector3) -> Matrix3 {
        Matrix3((v.x, 0, 0), (0, v.y, 0), (0, 0, v.z))
    }

    static func == (a: Matrix3, b: Matrix3) -> Bool {
        a.m.0 == b.m.0 && a.m.1 == b.m.1 && a.m.2 == b.m.2 &&
        a.m.3 == b.m.3 && a.m.4 == b.m.4 && a.m.5 == b.m.5 &&
        a.m.6 == b.m.6 && a.m.7 == b.m.7 && a.m.8 == b.m.8
    }

    static func * (a: Matrix3, v: Vector3) -> Vector3 {
        Vector3(a.m.0 * v.x + a.m.1 * v.y + a.m.2 * v.z,
                a.m.3 * v.x + a.m.4 * v.y + a.m.5 * v.z,
                a.m.6 * v.x + a.m.7 * v.y + a.m.8 * v.z)
    }

    static func * (a: Matrix3, b: Matrix3) -> Matrix3 {
        let c0 = a * Vector3(b.m.0, b.m.3, b.m.6)
        let c1 = a * Vector3(b.m.1, b.m.4, b.m.7)
        let c2 = a * Vector3(b.m.2, b.m.5, b.m.8)
        return Matrix3(columns: c0, c1, c2)
    }

    var inverse: Matrix3 {
        let (a, b, c, d, e, f, g, h, i) = m
        let A = e * i - f * h, B = -(d * i - f * g), C = d * h - e * g
        let det = a * A + b * B + c * C
        precondition(det != 0, "singular colour matrix")
        let s = 1 / det
        return Matrix3((A * s, -(b * i - c * h) * s, (b * f - c * e) * s),
                       (B * s, (a * i - c * g) * s, -(a * f - c * d) * s),
                       (C * s, -(a * h - b * g) * s, (a * e - b * d) * s))
    }
}

struct Vector3: Sendable, Equatable {
    var x: Double, y: Double, z: Double
    init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    init(_ a: [Double]) { self.init(a[0], a[1], a[2]) }
    var array: [Double] { [x, y, z] }
    func map(_ f: (Double) -> Double) -> Vector3 { Vector3(f(x), f(y), f(z)) }
    static func / (a: Vector3, b: Vector3) -> Vector3 { Vector3(a.x / b.x, a.y / b.y, a.z / b.z) }
}
