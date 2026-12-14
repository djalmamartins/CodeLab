import Foundation

/// Repositório Git da pasta do projeto: remoto (GitHub), branch e alterações pendentes. Só leitura.
public struct GitInfo: Equatable, Sendable {
    public var remote: String?
    public var branch: String?
    public var changedFiles: Int

    public init(remote: String?, branch: String?, changedFiles: Int) {
        self.remote = remote
        self.branch = branch
        self.changedFiles = changedFiles
    }

    /// Endereço web do remoto: git@github.com:dono/repo.git ou https://github.com/dono/repo.git -> https://github.com/dono/repo
    public var webURL: URL? {
        guard var value = remote?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.hasPrefix("git@") {
            value = "https://" + value.dropFirst(4).replacingOccurrences(of: ":", with: "/")
        } else if value.hasPrefix("ssh://git@") {
            value = "https://" + value.dropFirst("ssh://git@".count)
        }
        if value.hasSuffix(".git") { value.removeLast(4) }
        // Tira usuário e token de URLs como https://user:token@github.com/...
        if var components = URLComponents(string: value) {
            components.user = nil
            components.password = nil
            return components.scheme?.hasPrefix("http") == true ? components.url : nil
        }
        return nil
    }

    /// Nome curto, como djalmamartins/connect.
    public var shortName: String? {
        guard let url = webURL else { return nil }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? url.host : path
    }

    public static func read(folder: URL, runner: CommandRunning = ProcessRunner()) async -> GitInfo? {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path),
              let git = ProcessRunner.locate("git") else { return nil }
        let path = folder.path
        let remote = try? await runner.run(git, ["-C", path, "remote", "get-url", "origin"])
        let branch = try? await runner.run(git, ["-C", path, "branch", "--show-current"])
        let status = try? await runner.run(git, ["-C", path, "status", "--porcelain"])
        func text(_ result: CommandResult?) -> String? {
            guard let result, result.succeeded else { return nil }
            let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        let changed = text(status)?.split(separator: "\n").count ?? 0
        return GitInfo(remote: text(remote), branch: text(branch), changedFiles: changed)
    }
}
