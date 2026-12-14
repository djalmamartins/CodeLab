// swift-tools-version: 6.2
import PackageDescription

var targets: [Target] = [
    // Lógica sem interface: projetos, Apache, certificados, banco e Docker. Compila no macOS e no Linux.
    .target(name: "CodeLabCore"),
    // Linha de comando com as mesmas operações do app.
    .executableTarget(name: "codelab-cli", dependencies: ["CodeLabCore"]),
    .testTarget(name: "CodeLabCoreTests", dependencies: ["CodeLabCore"]),
]
var products: [Product] = [
    .executable(name: "codelab-cli", targets: ["codelab-cli"]),
    .library(name: "CodeLabCore", targets: ["CodeLabCore"]),
]

#if os(macOS)
// App nativo em SwiftUI com Liquid Glass (macOS 26). Fica fora no Linux, onde rodam só o núcleo e os testes (CI).
targets.append(.executableTarget(name: "CodeLab", dependencies: ["CodeLabCore"]))
products.insert(.executable(name: "CodeLab", targets: ["CodeLab"]), at: 0)
#endif

let package = Package(
    name: "CodeLab",
    defaultLocalization: "pt-BR",
    platforms: [.macOS(.v26)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v5]
)
