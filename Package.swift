// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CodeLab",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CodeLabCore", targets: ["CodeLabCore"]),
        .executable(name: "CodeLab", targets: ["CodeLab"])
    ],
    targets: [
        .target(
            name: "CodeLabCore",
            path: "Sources/CodeLabCore"
        ),
        .executableTarget(
            name: "CodeLab",
            dependencies: ["CodeLabCore"],
            path: "Sources/CodeLab",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "CodeLabTests",
            dependencies: ["CodeLabCore"],
            path: "Tests/CodeLabTests"
        )
    ]
)
