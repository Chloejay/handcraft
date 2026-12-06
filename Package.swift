// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CraftCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CraftCore", targets: ["CraftCore"]),
        .library(name: "CraftRendering", targets: ["CraftRendering"]),
    ],
    targets: [
        // Domain IR, procedural compiler and validator. No UI dependencies.
        .target(name: "CraftCore"),
        // Deterministic schematic geometry derived from validated recipes. No UI dependencies.
        .target(name: "CraftRendering", dependencies: ["CraftCore"]),
        .testTarget(name: "CraftCoreTests", dependencies: ["CraftCore"]),
        .testTarget(name: "CraftRenderingTests", dependencies: ["CraftCore", "CraftRendering"]),
    ]
)
