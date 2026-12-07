// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CraftCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CraftCore", targets: ["CraftCore"]),
        .library(name: "CraftRendering", targets: ["CraftRendering"]),
        .library(name: "CraftKnowledge", targets: ["CraftKnowledge"]),
        .library(name: "CraftAgent", targets: ["CraftAgent"]),
        .library(name: "CraftVideo", targets: ["CraftVideo"]),
    ],
    targets: [
        // Domain IR, procedural compiler and validator. No UI dependencies.
        .target(name: "CraftCore"),
        // Deterministic schematic geometry derived from validated recipes. No UI dependencies.
        .target(name: "CraftRendering", dependencies: ["CraftCore"]),
        // Craft knowledge as checked data, and the generic compiler that turns it into validated steps.
        .target(name: "CraftKnowledge", resources: [.copy("Knowledge")]),
        // Perceive, reason, assess, then act over the knowledge. No UI dependencies.
        .target(name: "CraftAgent", dependencies: ["CraftKnowledge"]),
        // Schematic layout for any validated weave, and the guide video drawn from the agent's plan.
        .target(name: "CraftVideo", dependencies: ["CraftKnowledge", "CraftAgent"], resources: [.copy("Atelier")]),
        // Provider-independent video generation: clip requests from procedural operations, clip verification, recovery.
        .target(name: "CraftGeneration", dependencies: ["CraftKnowledge"]),
        .executableTarget(name: "morrow-agent", dependencies: ["CraftKnowledge", "CraftAgent", "CraftVideo", "CraftGeneration"]),
        .testTarget(name: "CraftCoreTests", dependencies: ["CraftCore"]),
        .testTarget(name: "CraftRenderingTests", dependencies: ["CraftCore", "CraftRendering"]),
        .testTarget(name: "CraftAgentTests", dependencies: ["CraftCore", "CraftKnowledge", "CraftAgent", "CraftVideo", "CraftGeneration"]),
    ]
)
