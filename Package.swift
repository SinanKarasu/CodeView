// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CodeView",
    platforms: [
        .macOS("26.0"),
        .iOS("26.0"),
        .visionOS("26.0"),
    ],
    products: [
        .library(name: "CodeView", targets: ["CodeView"]),
    ],
    targets: [
        .target(name: "CodeView"),
        .testTarget(name: "CodeViewTests", dependencies: ["CodeView"]),
    ]
)
