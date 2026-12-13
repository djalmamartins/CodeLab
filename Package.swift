// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CodeLab",
    defaultLocalization: "pt-BR",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "CodeLab", targets: ["CodeLab"]),
        .executable(name: "codelab-cli", targets: ["codelab-cli"]),
        .library(name: "CodeLabCore", targets: ["CodeLabCore"]),
    ],
    targets: [
        // Lógica sem interface: projetos, Apache, certificados, banco e Docker.
        .target(name: "CodeLabCore"),
        // App nativo em SwiftUI com Liquid Glass (macOS 26).
        .executableTarget(name: "CodeLab", dependencies: ["CodeLabCore"]),
        // Linha de comando com as mesmas operações do app.
        .executableTarget(name: "codelab-cli", dependencies: ["CodeLabCore"]),
        .testTarget(name: "CodeLabCoreTests", dependencies: ["CodeLabCore"]),
    ],
    swiftLanguageModes: [.v5]
)
