// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Placy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PlacyCore"),
        .target(name: "TouchPosition"),
        .executableTarget(name: "Placy", dependencies: ["PlacyCore", "TouchPosition"]),
        .testTarget(name: "PlacyTests", dependencies: ["PlacyCore", "Placy"]),
    ]
)
