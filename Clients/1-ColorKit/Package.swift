// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
// External ColorKit consumer: public API only, offline, no other package.
import PackageDescription

let package = Package(
    name: "ColorKitConsumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "colorkit-consumer", dependencies: [.product(name: "ColorKit", package: "Swift-Color")]),
    ]
)
