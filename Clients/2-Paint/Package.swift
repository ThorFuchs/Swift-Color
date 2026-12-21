// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
// External Paint consumer: public API only, offline. Writes one SVG with every portable paint.
import PackageDescription

let package = Package(
    name: "PaintConsumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "paint-consumer", dependencies: [
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
    ]
)
