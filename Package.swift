// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "VideoCompactor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "VideoCompactorCore",
            targets: ["VideoCompactorCore"]
        ),
        .executable(
            name: "VideoCompactorApp",
            targets: ["VideoCompactorApp"]
        ),
        .executable(
            name: "video-compactor",
            targets: ["VideoCompactorCLI"]
        )
    ],
    targets: [
        .target(
            name: "VideoCompactorCore",
            path: "Sources/VideoCompactorCore"
        ),
        .executableTarget(
            name: "VideoCompactorApp",
            dependencies: ["VideoCompactorCore"],
            path: "Sources/VideoCompactorApp"
        ),
        .executableTarget(
            name: "VideoCompactorCLI",
            dependencies: ["VideoCompactorCore"],
            path: "Sources/VideoCompactorCLI"
        ),
        .testTarget(
            name: "VideoCompactorCoreTests",
            dependencies: ["VideoCompactorCore"],
            path: "Tests/VideoCompactorCoreTests"
        )
    ]
)
