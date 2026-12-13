import Foundation

/// O que o CodeLab precisa no Mac e como instalar o que faltar.
/// mkcert e Git instalam em segundo plano pelo Homebrew (sem senha).
/// Homebrew e Docker Desktop pedem a senha de administrador, então abrem no Terminal.
public enum Prerequisite: String, CaseIterable, Identifiable, Sendable {
    case homebrew
    case docker
    case mkcert
    case git

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .homebrew: return "Homebrew"
        case .docker: return "Docker Desktop"
        case .mkcert: return "mkcert"
        case .git: return "Git"
        }
    }

    public var purpose: String {
        switch self {
        case .homebrew: return "Instala e atualiza as outras ferramentas."
        case .docker: return "Roda Apache, PHP, MariaDB e o DNS local."
        case .mkcert: return "Gera os certificados HTTPS dos sites .lab."
        case .git: return "Controle de versão dos projetos."
        }
    }

    /// Instala sem interação (não precisa de senha).
    public var installsInBackground: Bool { self == .mkcert || self == .git }

    /// Fórmula ou cask do Homebrew.
    public var brewArguments: [String] {
        switch self {
        case .homebrew: return []
        case .docker: return ["install", "--cask", "docker-desktop"]
        case .mkcert: return ["install", "mkcert", "nss"]
        case .git: return ["install", "git"]
        }
    }
}

public struct PrerequisiteReport: Sendable, Equatable {
    public var installed: Set<Prerequisite>
    /// Docker instalado, mas o motor não está respondendo (app fechado).
    public var dockerInstalledButStopped: Bool

    public init(installed: Set<Prerequisite>, dockerInstalledButStopped: Bool) {
        self.installed = installed
        self.dockerInstalledButStopped = dockerInstalledButStopped
    }

    public var missing: [Prerequisite] { Prerequisite.allCases.filter { !installed.contains($0) } }
    public var isComplete: Bool { missing.isEmpty }
}

public struct Prerequisites: Sendable {
    public let runner: CommandRunning
    public let fileExists: @Sendable (String) -> Bool

    public init(runner: CommandRunning = ProcessRunner(), fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        self.runner = runner
        self.fileExists = fileExists
    }

    public static let dockerApps = ["/Applications/Docker.app", "/Applications/OrbStack.app"]

    public var brewPath: String? { ProcessRunner.locate("brew") }

    public func check() async -> PrerequisiteReport {
        var installed = Set<Prerequisite>()
        if brewPath != nil { installed.insert(.homebrew) }
        if ProcessRunner.locate("mkcert") != nil { installed.insert(.mkcert) }
        if await hasGit() { installed.insert(.git) }

        let dockerApp = Self.dockerApps.contains(where: fileExists) || ProcessRunner.locate("docker") != nil
        if dockerApp { installed.insert(.docker) }
        var stopped = false
        if dockerApp, let docker = ProcessRunner.locate("docker") {
            let info = try? await runner.run(docker, ["info", "--format", "{{.ServerVersion}}"])
            stopped = info?.succeeded != true
        }
        return PrerequisiteReport(installed: installed, dockerInstalledButStopped: stopped)
    }

    /// /usr/bin/git existe sempre no macOS, mas sem as Command Line Tools ele só abre o instalador da Apple.
    private func hasGit() async -> Bool {
        if let git = ProcessRunner.locate("git"), git != "/usr/bin/git" { return true }
        guard fileExists("/usr/bin/xcode-select") else { return ProcessRunner.locate("git") != nil }
        let result = try? await runner.run("/usr/bin/xcode-select", ["-p"])
        return result?.succeeded == true
    }

    /// Instala em segundo plano (mkcert, Git). Exige Homebrew.
    public func installInBackground(_ item: Prerequisite) async throws {
        guard item.installsInBackground else { throw CodeLabError.commandFailed("\(item.title) precisa ser instalado pelo Terminal.") }
        guard let brew = brewPath else { throw CodeLabError.toolMissing("Homebrew") }
        let result = try await runner.run(brew, item.brewArguments)
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
    }

    /// Script para o Terminal: instala o que falta e precisa de senha (Homebrew, Docker Desktop),
    /// e de quebra o resto. Cada passo só roda se ainda faltar.
    public static func terminalScript(for missing: [Prerequisite]) -> String {
        var lines = [
            "#!/bin/zsh",
            "clear",
            "echo 'CodeLab · preparando este Mac'",
            "echo",
            "set -e",
        ]
        if missing.contains(.homebrew) {
            lines += [
                "if ! command -v brew >/dev/null 2>&1 && [ ! -x /opt/homebrew/bin/brew ]; then",
                "  echo '→ Instalando o Homebrew (vai pedir a sua senha)…'",
                "  /bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"",
                "fi",
            ]
        }
        lines += [
            "if [ -x /opt/homebrew/bin/brew ]; then eval \"$(/opt/homebrew/bin/brew shellenv)\"; fi",
            "if [ -x /usr/local/bin/brew ]; then eval \"$(/usr/local/bin/brew shellenv)\"; fi",
        ]
        for item in missing where item != .homebrew {
            lines += [
                "echo '→ Instalando \(item.title)…'",
                "brew \(item.brewArguments.joined(separator: " "))",
            ]
        }
        if missing.contains(.docker) {
            lines += ["open -a Docker || true"]
        }
        lines += [
            "echo",
            "echo 'Pronto. Volte ao CodeLab e clique em Verificar de novo.'",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    public static func writeTerminalScript(for missing: [Prerequisite]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-preparar-mac.command")
        try terminalScript(for: missing).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
