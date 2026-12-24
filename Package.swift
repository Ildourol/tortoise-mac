// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tortoise",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TortoiseCore", targets: ["TortoiseCore"]),
        .executable(name: "Tortoise", targets: ["Tortoise"]),
        .executable(name: "tortoise", targets: ["tortoise"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        // Core non-UI library: zero third-party dependencies (ADR-001).
        .target(name: "TortoiseCore"),
        // Native macOS SwiftUI launcher app. `scripts/build-app.sh` wraps it into Tortoise.app.
        .executableTarget(
            name: "Tortoise",
            dependencies: ["TortoiseCore"]
        ),
        // Developer & power-user CLI over TortoiseCore.
        .executableTarget(
            name: "tortoise",
            dependencies: [
                "TortoiseCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/TortoiseCLI"
        ),
        .testTarget(name: "TortoiseCoreTests", dependencies: ["TortoiseCore"]),
    ]
)
