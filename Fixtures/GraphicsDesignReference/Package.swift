// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
//
// Regenerates Tests/PaintTests/Fixtures/graphics-design-reference.json by running the donor
// implementation (Swift-Graphics-Design at the pinned revision) itself. Not part of the package
// graph of Swift-Color; run it only to refresh the fixture:
//
//   swift run --package-path Fixtures/GraphicsDesignReference generate-reference \
//       > Tests/PaintTests/Fixtures/graphics-design-reference.json
import PackageDescription

let package = Package(
    name: "GraphicsDesignReference",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Graphics-Design.git",
                 revision: "f37d13760d7980f4716add0dc89656b4e5244676"),
    ],
    targets: [
        .executableTarget(name: "generate-reference", dependencies: [
            .product(name: "GraphicsDesign", package: "Swift-Graphics-Design"),
        ]),
    ]
)
