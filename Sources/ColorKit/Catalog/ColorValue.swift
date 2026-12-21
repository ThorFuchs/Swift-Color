// SPDX-License-Identifier: Apache-2.0

/// A colour as it is written down: a colour space, its components exactly as
/// authored, and an alpha.
///
/// This is the value of a DTCG 2025.10 `color` token. ``Color`` is the
/// colorimetric value without alpha; converting the components to ``Color``
/// and back can differ in the last bits, so catalogues keep the authored
/// components here and compare them exactly.
public struct ColorValue: Hashable, Sendable, CustomStringConvertible {
    public let colorSpace: ColorSpace
    /// The components in ``colorSpace`` order, exactly as authored.
    public let components: [Double]
    /// Opacity in 0…1.
    public let alpha: Double

    public enum Invalid: Error, Equatable, Sendable {
        case componentCount(Int)
        case notFinite
        case alphaOutOfRange(Double)
        /// A component of a device space (sRGB, Display P3) outside 0…1.
        case componentOutOfRange(index: Int, value: Double)
    }

    /// Device-space components must lie in 0…1, as DTCG requires; other
    /// spaces only need finite numbers.
    public init(_ space: ColorSpace, components: [Double], alpha: Double = 1) throws(Invalid) {
        guard components.count == 3 else { throw .componentCount(components.count) }
        guard (components + [alpha]).allSatisfy(\.isFinite) else { throw .notFinite }
        guard (0...1).contains(alpha) else { throw .alphaOutOfRange(alpha) }
        if space.isBounded {
            for (i, c) in components.enumerated() where !(0...1).contains(c) {
                throw .componentOutOfRange(index: i, value: c)
            }
        }
        self.colorSpace = space; self.components = components; self.alpha = alpha
    }

    /// The exact sRGB value of an `RGBColor`.
    public init(_ rgb: RGBColor) throws(Invalid) {
        try self.init(.srgb, components: [rgb.red, rgb.green, rgb.blue], alpha: rgb.alpha)
    }

    /// The colorimetric colour, without alpha.
    public var color: Color { Color(colorSpace, components: components) }

    /// The same value as `RGBColor`, without any conversion, if it is written in sRGB.
    public var srgb: RGBColor? {
        guard colorSpace == .srgb else { return nil }
        return RGBColor(red: components[0], green: components[1], blue: components[2], alpha: alpha)
    }

    /// The value encoded in sRGB with its alpha. sRGB values are returned unchanged; other spaces
    /// are converted, and a colour outside sRGB fails unless `mapping` is given.
    public func rgbColor(mapping: GamutMapping? = nil) throws(GamutError) -> RGBColor {
        if let srgb { return srgb }
        let c = mapping.map { color.mapped(into: .srgb, using: $0) } ?? color
        return try RGBColor(c, alpha: alpha)
    }

    /// `#rrggbb` (or `#rrggbbaa` when not opaque) of the sRGB encoding, rounded to 8 bits.
    public func hex(mapping: GamutMapping? = nil) throws(GamutError) -> String {
        let rgb = try rgbColor(mapping: mapping)
        var channels = [rgb.red, rgb.green, rgb.blue]
        if rgb.alpha != 1 { channels.append(rgb.alpha) }
        return "#" + channels.map { v in
            let s = String(Int((v * 255).rounded()), radix: 16)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }

    public var description: String {
        "\(colorSpace.rawValue)(\(components.map { "\($0)" }.joined(separator: " ")) / \(alpha))"
    }
}

extension ColorSpace {
    /// The DTCG 2025.10 `colorSpace` name, or `nil` for a space DTCG does not name
    /// (linear Display P3).
    public var dtcgName: String? {
        self == .linearDisplayP3 ? nil : rawValue
    }

    /// The space for a DTCG 2025.10 `colorSpace` name that ColorKit supports.
    public init?(dtcgName: String) {
        guard let space = ColorSpace(rawValue: dtcgName), space.dtcgName != nil else { return nil }
        self = space
    }
}
