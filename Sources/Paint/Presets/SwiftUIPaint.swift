// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import ColorKit
import SwiftUI

@available(macOS 15, iOS 18, visionOS 2, *)
extension ResolvedMesh {
    /// The mesh as a SwiftUI `MeshGradient` in device sRGB.
    public var swiftUIMeshGradient: MeshGradient {
        MeshGradient(width: width, height: height,
                     points: points.map { SIMD2<Float>(Float($0.x), Float($0.y)) },
                     colors: colors.map { $0.srgbEncoded.swiftUIColor },
                     background: background.srgbEncoded.swiftUIColor,
                     smoothsColors: smoothsColors)
    }
}

@available(macOS 15, iOS 18, visionOS 2, *)
extension GradientPreset {
    /// The gradient as a SwiftUI shape style. Its geometry is in the shape's unit box.
    public var swiftUIStyle: AnyShapeStyle {
        let gradient = Gradient(stops: stops.map {
            Gradient.Stop(color: $0.color.srgbEncoded.swiftUIColor, location: $0.position)
        })
        switch geometry {
        case .linear(let a, let b):
            return AnyShapeStyle(LinearGradient(gradient: gradient, startPoint: UnitPoint(x: a.x, y: a.y),
                                                endPoint: UnitPoint(x: b.x, y: b.y)))
        case .radial(let c, let r0, let r1):
            return AnyShapeStyle(EllipticalGradient(gradient: gradient, center: UnitPoint(x: c.x, y: c.y),
                                                    startRadiusFraction: r0, endRadiusFraction: r1))
        case .angular(let c, let a0, let a1):
            return AnyShapeStyle(AngularGradient(gradient: gradient, center: UnitPoint(x: c.x, y: c.y),
                                                 startAngle: .degrees(a0), endAngle: .degrees(a1)))
        }
    }
}

extension ColorKit.RGBColor {
    var swiftUIColor: SwiftUI.Color {
        SwiftUI.Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}
#endif
