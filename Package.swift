// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-Color holds the colour logic of the Swift diagram family.
//
// - `ColorKit`: colour spaces and conversion, palettes, semantic colour logic
//   and the colour tables.
// - `Paint`: everything a shape can be filled with beyond one colour:
//   gradients and fill patterns (SVG). It builds on ColorKit.
//
// Colour specimens (colour wheels, swatches) are an engine of their own in
// Swift-Color-Graphics, which depends on this package.
//
//   Swift-Color → Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
let package = Package(
    name: "Swift-Color",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "ColorKit", targets: ["ColorKit"]),
        .library(name: "Paint", targets: ["Paint"]),
    ],
    targets: [
        .target(name: "ColorKit"),
        .target(name: "Paint", dependencies: ["ColorKit"], resources: [.copy("Resources/Patterns")]),
        .testTarget(name: "ColorKitTests", dependencies: ["ColorKit"]),
        .testTarget(name: "PaintTests", dependencies: ["Paint"]),
    ],
    swiftLanguageModes: [.v6]
)
