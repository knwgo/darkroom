// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "darkroom",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DarkroomCore",
            targets: ["DarkroomCore"]
        ),
        .executable(
            name: "darkroom",
            targets: ["darkroom"]
        )
    ],
    targets: [
        .target(
            name: "DarkroomCore",
            dependencies: [],
            resources: [
                .copy("Resources/FilmLUTs")
            ]
        ),
        .executableTarget(
            name: "darkroom",
            dependencies: ["DarkroomCore"],
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "darkroom-verify",
            dependencies: ["DarkroomCore"]
        ),
        .testTarget(
            name: "DarkroomCoreTests",
            dependencies: ["DarkroomCore"]
        )
    ]
)
