import Foundation

/// Assistentes de código de linha de comando que o CodeLab abre na pasta do projeto.
public enum AIAssistant: String, CaseIterable, Identifiable, Sendable {
    case claude
    case codex

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex (ChatGPT)"
        }
    }

    /// Nome do executável.
    public var executable: String { rawValue }

    /// Como instalar, quando ainda não está no Mac.
    public var installCommand: String {
        switch self {
        case .claude: return "curl -fsSL https://claude.ai/install.sh | bash"
        case .codex: return "brew install --cask codex"
        }
    }

    public func arguments(for level: AIPermissionLevel) -> [String] {
        switch (self, level) {
        case (_, .ask): return []
        case (.claude, .acceptEdits): return ["--permission-mode", "acceptEdits"]
        case (.claude, .everything): return ["--dangerously-skip-permissions"]
        case (.codex, .acceptEdits): return ["--sandbox", "workspace-write"]
        case (.codex, .everything): return ["--dangerously-bypass-approvals-and-sandbox"]
        }
    }

    /// Texto que o assistente recebe sobre o ambiente, para saber rodar PHP, composer e banco no container.
    public static func context(for project: Project, dockerPath: String) -> String {
        if project.isDockerApp {
            return "Projeto \(project.name) no CodeLab: site https://\(project.domain), app em container Docker próprio (\(project.upstream ?? "")). Use docker compose da própria pasta para comandos do app."
        }
        return "Projeto \(project.name) no CodeLab: site https://\(project.domain), PHP \(project.phpVersion.rawValue) no container \(project.name). Rode php, composer e testes com: \(dockerPath) exec -w \(project.path) \(project.name) <comando>. Banco MariaDB: host db dentro do container\(project.database.map { ", banco \($0)" } ?? "")."
    }

    /// Script .command que o Terminal executa: entra na pasta e abre o assistente.
    public func commandScript(for project: Project, executablePath: String, level: AIPermissionLevel, dockerPath: String) -> String {
        let command = ([executablePath] + arguments(for: level)).map(ProjectShell.shellQuoted).joined(separator: " ")
        return """
        #!/bin/zsh -l
        clear
        echo "CodeLab · \(project.name) · \(title)"
        echo \(ProjectShell.shellQuoted(Self.context(for: project, dockerPath: dockerPath)))
        echo
        cd \(ProjectShell.shellQuoted(project.path)) || exit 1
        exec \(command)

        """
    }

    public func writeCommandFile(for project: Project, executablePath: String, level: AIPermissionLevel, dockerPath: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-\(rawValue)-\(project.name).command")
        try commandScript(for: project, executablePath: executablePath, level: level, dockerPath: dockerPath)
            .write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    /// Procura também onde os instaladores oficiais costumam colocar o executável.
    public var installedPath: String? {
        if let found = ProcessRunner.locate(executable) { return found }
        let home = NSHomeDirectory()
        let candidates = ["\(home)/.local/bin/\(executable)", "\(home)/.claude/local/\(executable)", "\(home)/.npm-global/bin/\(executable)"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

/// Quanto o assistente pode fazer sem perguntar.
public enum AIPermissionLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Pergunta antes de editar arquivos e rodar comandos.
    case ask
    /// Edita arquivos sozinho; pergunta antes de comandos arriscados.
    case acceptEdits
    /// Faz tudo sem perguntar (terminal, arquivos). Use só em projetos com Git e backup.
    case everything

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .ask: return "Perguntar antes de agir"
        case .acceptEdits: return "Editar arquivos sozinho"
        case .everything: return "Fazer tudo sem perguntar"
        }
    }
}
