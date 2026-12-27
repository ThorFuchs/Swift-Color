// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
//
// Regenerates Tests/PaintTests/Fixtures/graphics-design-reference.json by running the donor
// implementation itself. Not part of the package graph of Swift-Color:
//
//   swift run --package-path Fixtures/GraphicsDesignReference generate-reference \
//       > Tests/PaintTests/Fixtures/graphics-design-reference.json
//
// Sources/GraphicsDesign is an unchanged copy of that module from Swift-Graphics-Design at
// f37d13760d7980f4716add0dc89656b4e5244676 (see SHA256SUMS), so nothing is fetched.
import PackageDescription

let package = Package(
    name: "GraphicsDesignReference",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "GraphicsDesign", resources: [.copy("Resources")]),
        .executableTarget(name: "generate-reference", dependencies: ["GraphicsDesign"]),
    ],
    swiftLanguageModes: [.v6]
)
