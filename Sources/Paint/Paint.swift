// SPDX-License-Identifier: Apache-2.0
import ColorKit

/// What a shape is filled with.
public enum Paint: Hashable, Sendable, Codable {
    case color(RGBColor)
    /// A linear gradient along `angle` degrees, stops at offsets 0…1.
    case linearGradient(angle: Double, stops: [GradientStop])
    /// A vendored SVG fill pattern, by id, drawn in `foreground` on `background`.
    case pattern(id: String, foreground: RGBColor, background: RGBColor?)
}

public struct GradientStop: Hashable, Sendable, Codable {
    public var offset: Double
    public var color: RGBColor

    public init(offset: Double, color: RGBColor) {
        self.offset = offset
        self.color = color
    }
}
