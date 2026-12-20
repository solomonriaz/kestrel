// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Kestrel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "KestrelCore",
            targets: ["KestrelCore"]
        )
    ],
    targets: [
        .target(
            name: "KestrelCore",
            path: "Sources/KestrelCore"
        ),
        .testTarget(
            name: "KestrelCoreTests",
            dependencies: ["KestrelCore"],
            path: "Tests/KestrelCoreTests"
        )
    ]
)
