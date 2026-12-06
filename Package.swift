// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Ash",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "AshCalc"),
        .target(name: "AshWeb"),
        .target(name: "AshCatalog"),
        .target(name: "AshUsage"),
        .target(name: "AshSearch", dependencies: ["AshCatalog", "AshUsage"]),
        .target(name: "AshCore", dependencies: ["AshCalc", "AshWeb", "AshCatalog", "AshUsage", "AshSearch"]),
        .executableTarget(name: "Ash", dependencies: ["AshCore"]),
        .testTarget(name: "AshCalcTests", dependencies: ["AshCalc"]),
        .testTarget(name: "AshSearchTests", dependencies: ["AshSearch", "AshCatalog", "AshUsage"]),
        .testTarget(name: "AshTests", dependencies: ["Ash", "AshCore"]),
        .testTarget(name: "AshCoreTests", dependencies: ["AshCore"]),
    ]
)
