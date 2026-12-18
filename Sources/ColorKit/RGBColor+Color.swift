// SPDX-License-Identifier: Apache-2.0

// RGBColor is the sRGB codec of the family (hex strings, design-token
// values). It carries an alpha for interchange; the colour itself is `Color`.

extension Color {
    /// The colour of an sRGB value. The alpha is not part of a colour and is
    /// dropped; keep it with the paint that uses the colour.
    public init(_ rgb: RGBColor) {
        self = .srgb(rgb.red, rgb.green, rgb.blue)
    }

    /// Parses `#rgb` or `#rrggbb` as sRGB. A hex string with alpha is
    /// rejected, because a colour has no alpha.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 3 || digits.count == 6, let rgb = RGBColor(hex: hex) else { return nil }
        self.init(rgb)
    }

    /// The `#rrggbb` form in sRGB. Fails if the colour is outside sRGB.
    public func hex() throws(GamutError) -> String {
        let c = try encoded(in: .srgb)
        return "#" + c.map { channel in
            let v = Int((channel * 255).rounded(.toNearestOrEven))
            let s = String(v, radix: 16)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }
}

extension RGBColor {
    /// The sRGB encoding of `color` with the given opacity. Fails if the
    /// colour is outside sRGB; map it first with `Color.mapped(into:using:)`.
    public init(_ color: Color, alpha: Double = 1) throws(GamutError) {
        let c = try color.encoded(in: .srgb)
        self.init(red: c[0], green: c[1], blue: c[2], alpha: alpha)
    }
}
