// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
//
// Integration client: the Swift-Color foundation catalogue fed into Swift-Styles'
// DTCGResolver.foundation(colors:). Separate from the Swift-Color package graph, so Swift-Color
// itself never depends on Swift-Styles. The local checkout (../..) overrides the Swift-Color
// version that Swift-Styles requests, so this checks the colours of this branch.
import PackageDescription

let package = Package(
    name: "StylesFoundation",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git",
                 revision: "be202009989a5ca4c8ae974e9b7f58a606ff800d"),
    ],
    targets: [
        .target(name: "StylesFoundation", dependencies: [
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
        ]),
        .testTarget(name: "StylesFoundationTests", dependencies: ["StylesFoundation"],
                    resources: [.copy("Fixtures")]),
    ]
)
