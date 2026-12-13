import Foundation

/// "Terminal do projeto": um shell dentro do container do projeto, na pasta do projeto,
/// com a versão de PHP dele (composer, php artisan, etc.). Substitui SSH no ambiente local.
public enum ProjectShell {
    public static func dockerArguments(for project: Project) -> [String] {
        ["exec", "-it", "-w", project.path, project.name, "bash"]
    }

    /// Script .command que o Terminal do macOS executa ao ser aberto.
    public static func commandScript(for project: Project, dockerPath: String) -> String {
        let command = ([dockerPath] + dockerArguments(for: project)).map(shellQuoted).joined(separator: " ")
        return """
        #!/bin/zsh
        clear
        echo "CodeLab · \(project.name) · PHP \(project.phpVersion.rawValue)"
        cd \(shellQuoted(project.path)) 2>/dev/null
        exec \(command)

        """
    }

    public static func writeCommandFile(for project: Project, dockerPath: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-\(project.name).command")
        try commandScript(for: project, dockerPath: dockerPath).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
