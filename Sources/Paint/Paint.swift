// SPDX-License-Identifier: Apache-2.0
import ColorKit

/// What a shape is filled with.
public enum Paint: Hashable, Sendable, Codable {
    case color(RGBColor)
    /// A linear gradient along `angle` degrees, stops at offsets 0…1.
    case linearGradient(angle: Double, stops: [GradientStop])
    /// A vendored fill pattern, by id, drawn in `foreground` on `background`.
    /// Tile keys from ``TileCatalog`` (e.g. `dots.fine`) are valid ids; the
    /// foreground becomes the primary channel.
    case pattern(id: String, foreground: RGBColor, background: RGBColor?)
    /// A tile pattern with all its channel colours, cell size and phase.
    case tile(TileFill)
}

public struct GradientStop: Hashable, Sendable, Codable {
    public var offset: Double
    public var color: RGBColor

    public init(offset: Double, color: RGBColor) {
        self.offset = offset
        self.color = color
    }
}
