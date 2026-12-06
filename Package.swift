// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Ash",
    platforms: [.macOS(.v26)],
    targets: [
        // Built from numbat-ffi/ by scripts/build-numbat.sh.
        .binaryTarget(name: "AshNumbat", path: "build/AshNumbat.xcframework"),
        .target(name: "AshCore", dependencies: ["AshNumbat"]),
        .executableTarget(name: "Ash", dependencies: ["AshCore"]),
        .testTarget(name: "AshCoreTests", dependencies: ["AshCore"]),
    ]
)
