// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-Color is the colour library of the Swift platform.
//
// - `ColorKit`: colour spaces and conversion, gamut mapping, generation and
//   metrics, the foundation colour catalogue (DTCG 2025.10) and the palettes.
// - `Paint`: everything a shape is filled with beyond one colour: gradient and
//   mesh presets, tile patterns, a portable sampler and SVG/CSS/SwiftUI/raster
//   adapters. It builds on ColorKit.
//
// It depends on nothing. Semantic roles, modes and token resolution live in
// Swift-Styles; colour specimens in Swift-Color-Graphics.
let package = Package(
    name: "Swift-Color",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "ColorKit", targets: ["ColorKit"]),
        .library(name: "Paint", targets: ["Paint"]),
    ],
    targets: [
        .target(name: "ColorKit", resources: [.copy("Resources/Catalog")]),
        .target(name: "Paint", dependencies: ["ColorKit"], resources: [.copy("Resources/Patterns"), .copy("Resources/Presets")]),
        .testTarget(name: "ColorKitTests", dependencies: ["ColorKit"]),
        .testTarget(name: "PaintTests", dependencies: ["Paint"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v6]
)
