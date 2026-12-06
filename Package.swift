// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "CraftCore", platforms: [.iOS(.v17), .macOS(.v14)], products: [.library(name: "CraftCore", targets: ["CraftCore"])], targets: [.target(name: "CraftCore"), .testTarget(name: "CraftCoreTests", dependencies: ["CraftCore"])])
