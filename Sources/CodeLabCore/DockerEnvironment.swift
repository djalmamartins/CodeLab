import Foundation

public struct ServiceStatus: Identifiable, Hashable, Sendable {
    public var id: String { service }
    public let service: String
    public let state: String
    public let status: String

    public var isRunning: Bool { state == "running" }
}

/// Fala com o docker compose do ambiente.
public struct DockerEnvironment: Sendable {
    public let runner: CommandRunning
    public let directory: URL

    public init(runner: CommandRunning, directory: URL) {
        self.runner = runner
        self.directory = directory
    }

    /// Serviços fixos do ambiente. Os containers dos projetos vêm de generated/projects.compose.yaml.
    public static let services = ["httpd", "db", "phpmyadmin", "mailpit", "dns"]
    public static let imageServices = ["php81", "php82", "php83", "php84"]

    public var projectsComposeFile: URL { directory.appendingPathComponent("generated/projects.compose.yaml") }

    public var dockerPath: String? { ProcessRunner.locate("docker") }

    public func isDockerRunning() async -> Bool {
        guard let docker = dockerPath else { return false }
        return (try? await runner.run(docker, ["info", "--format", "{{.ServerVersion}}"]).succeeded) ?? false
    }

    @discardableResult
    public func compose(_ arguments: [String], input: Data? = nil) async throws -> CommandResult {
        guard let docker = dockerPath else { throw CodeLabError.toolMissing("Docker") }
        return try await runner.run(
            docker,
            ["compose", "--project-directory", directory.path,
             "-f", directory.appendingPathComponent("compose.yaml").path,
             "-f", projectsComposeFile.path] + arguments,
            cwd: directory,
            input: input
        )
    }

    @discardableResult
    private func checked(_ arguments: [String], input: Data? = nil) async throws -> CommandResult {
        let result = try await compose(arguments, input: input)
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
        return result
    }

    /// Sobe tudo. Na primeira vez constrói as imagens, o que leva alguns minutos.
    public func start() async throws {
        guard await isDockerRunning() else { throw CodeLabError.dockerUnavailable }
        try await checked(["--profile", "images", "build"] + Self.imageServices)
        try await checked(["build"])
        try await checked(["up", "-d", "--remove-orphans"])
        // Containers php81…php84 de versões anteriores: as imagens ficam, os containers saem.
        _ = try? await compose(["--profile", "images", "rm", "--stop", "--force"] + Self.imageServices)
    }

    /// Cria ou recria o container de um projeto (por exemplo, depois de trocar a versão do PHP).
    public func startProjectContainer(_ name: String, phpVersion: PHPVersion) async throws {
        try await ensureImage(for: phpVersion)
        try await checked(["up", "-d", "--no-deps", name])
    }

    /// Constrói a imagem codelab-php:<versão> se ela ainda não existir.
    public func ensureImage(for version: PHPVersion) async throws {
        guard let docker = dockerPath else { throw CodeLabError.toolMissing("Docker") }
        let inspect = try await runner.run(docker, ["image", "inspect", "codelab-php:\(version.rawValue)", "--format", "{{.Id}}"])
        if !inspect.succeeded {
            try await checked(["--profile", "images", "build", version.serviceName])
        }
    }

    public func removeProjectContainer(_ name: String) async throws {
        try await checked(["rm", "--stop", "--force", name])
    }

    // MARK: - Todos os ambientes do Docker no Mac

    public func allComposeProjects() async throws -> [ComposeProject] {
        guard let docker = dockerPath else { throw CodeLabError.toolMissing("Docker") }
        let result = try await runner.run(docker, ["ps", "--all", "--no-trunc", "--format", "{{json .}}"])
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
        return ComposeProject.parse(result.stdout)
    }

    /// Liga ou desliga um ambiente compose qualquer sem apagar nada (start/stop, nunca down).
    public func setComposeProject(_ name: String, running: Bool) async throws {
        guard let docker = dockerPath else { throw CodeLabError.toolMissing("Docker") }
        let result = try await runner.run(docker, ["compose", "-p", name, running ? "start" : "stop"])
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
    }

    /// Projeto compose dono de um container com este nome, se existir algum.
    public func containerOwner(named name: String) async -> String? {
        guard let docker = dockerPath,
              let result = try? await runner.run(docker, ["ps", "--all", "--filter", "name=^/?\(name)$", "--format", "{{.Names}}|{{.Label \"com.docker.compose.project\"}}"]),
              result.succeeded else { return nil }
        for line in result.stdout.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.first == name else { continue }
            let owner = parts.count > 1 ? parts[1] : ""
            return owner.isEmpty ? "(container avulso)" : owner
        }
        return nil
    }

    public func stop() async throws {
        try await checked(["down"])
    }

    public func restart() async throws {
        try await checked(["restart"])
    }

    /// Recria todos os containers do CodeLab com a configuração atual (portas, redes, imagens).
    /// `restart` não basta: ele mantém as portas antigas de cada container.
    public func recreateAll() async throws {
        guard await isDockerRunning() else { throw CodeLabError.dockerUnavailable }
        try await checked(["--profile", "images", "build"] + Self.imageServices)
        try await checked(["build"])
        try await checked(["up", "-d", "--force-recreate", "--remove-orphans"])
        _ = try? await compose(["--profile", "images", "rm", "--stop", "--force"] + Self.imageServices)
    }

    public func status() async throws -> [ServiceStatus] {
        let result = try await checked(["ps", "--all", "--format", "json"])
        return Self.parseStatus(result.stdout)
    }

    public func isApacheRunning() async -> Bool { await isRunning("httpd") }

    public func isRunning(_ service: String) async -> Bool {
        guard let result = try? await compose(["ps", "--status", "running", "--quiet", service]) else { return false }
        return result.succeeded && !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `docker compose ps --format json` devolve um objeto por linha (versões novas) ou um array (antigas).
    public static func parseStatus(_ output: String) -> [ServiceStatus] {
        struct Entry: Decodable {
            let Service: String
            let State: String
            let Status: String?
        }
        let decoder = JSONDecoder()
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries: [Entry] = []
        if trimmed.hasPrefix("[") {
            entries = (try? decoder.decode([Entry].self, from: Data(trimmed.utf8))) ?? []
        } else {
            entries = trimmed.split(separator: "\n").compactMap { try? decoder.decode(Entry.self, from: Data($0.utf8)) }
        }
        return entries
            .map { ServiceStatus(service: $0.Service, state: $0.State, status: $0.Status ?? $0.State) }
            .sorted { (services.firstIndex(of: $0.service) ?? 99) < (services.firstIndex(of: $1.service) ?? 99) }
    }

    /// Testa a configuração e recarrega o Apache sem derrubar conexões.
    public func reloadApache() async throws {
        let test = try await compose(["exec", "-T", "httpd", "httpd", "-t"])
        guard test.succeeded else { throw CodeLabError.apacheConfigInvalid(test.combinedOutput) }
        try await checked(["exec", "-T", "httpd", "httpd", "-k", "graceful"])
    }

    public func testApacheConfiguration() async throws -> CommandResult {
        try await compose(["exec", "-T", "httpd", "httpd", "-t"])
    }

    /// Cria o banco se ainda não existir. Espera o MariaDB ficar pronto logo depois de subir.
    public func createDatabase(_ name: String, rootPassword: String) async throws {
        guard name.range(of: #"^[A-Za-z0-9_]{1,64}$"#, options: .regularExpression) != nil else {
            throw CodeLabError.commandFailed("Nome de banco inválido: \(name)")
        }
        let sql = "CREATE DATABASE IF NOT EXISTS `\(name)` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
        var lastOutput = ""
        for attempt in 0..<20 {
            let result = try await compose(["exec", "-T", "-e", "MYSQL_PWD=\(rootPassword)", "db", "mariadb", "-uroot", "-e", sql])
            if result.succeeded { return }
            lastOutput = result.combinedOutput
            if attempt < 19 { try await Task.sleep(nanoseconds: 1_500_000_000) }
        }
        throw CodeLabError.commandFailed("Não foi possível criar o banco \(name).\n\(lastOutput)")
    }

    public func logs(service: String, lines: Int = 200) async throws -> String {
        try await checked(["logs", "--no-color", "--tail", "\(lines)", service]).combinedOutput
    }
}
