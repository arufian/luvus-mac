// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LuvusMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LuvusMacClient", targets: ["LuvusApp"]),
        .library(name: "LuvusCore", targets: ["LuvusCore"]),
    ],
    targets: [
        .target(name: "LuvusCore"),
        .executableTarget(
            name: "LuvusApp",
            dependencies: ["LuvusCore"]
        ),
        .testTarget(
            name: "LuvusCoreTests",
            dependencies: ["LuvusCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "LuvusE2ETests",
            dependencies: ["LuvusCore"]
        ),
    ]
)
