import Foundation

/// Nomes .lab com mais de um nível (ex.: erp.connect.lab) que já aparecem registrados no Mac:
/// /etc/hosts e seus backups, configurações de ambientes Docker (inclusive os antigos e parados),
/// arquivos .env dos projetos e variáveis dos containers. Serve para o CodeLab mostrar os subdomínios
/// que já existem, mesmo os que hoje respondem só pelo curinga *.<projeto>.lab.
public struct RegisteredHosts: Sendable {
    /// host → onde ele aparece (descrições curtas, para a tela).
    public private(set) var sources: [String: Set<String>] = [:]

    public init() {}

    public var hosts: [String] { sources.keys.sorted() }

    /// Até `limit` fontes, e "+N" para o resto, para caber numa linha.
    public static func summary(_ sources: [String], limit: Int = 3) -> String {
        let shown = sources.prefix(limit).joined(separator: " · ")
        return sources.count > limit ? "\(shown) · +\(sources.count - limit)" : shown
    }

    public mutating func add(_ host: String, source: String) {
        sources[host, default: []].insert(source)
    }

    public mutating func scan(text: String, source: String) {
        for host in Self.hosts(in: text) { add(host, source: source) }
    }

    public mutating func merge(_ other: RegisteredHosts) {
        for (host, list) in other.sources { sources[host, default: []].formUnion(list) }
    }

    /// Acha nomes como erp.connect.lab num texto qualquer (hosts, nginx, Apache, .env, YAML).
    public static func hosts(in text: String) -> Set<String> {
        let pattern = #"(?<![A-Za-z0-9.-])((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.){2,}lab)(?![A-Za-z0-9-])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var found: Set<String> = []
        for match in regex.matches(in: text, range: range) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            let host = text[r].lowercased()
            // Ignora o curinga escrito em configs (*.connect.lab) e e-mails (algo@connect.lab não tem 2 níveis antes).
            guard !host.hasPrefix("*") else { continue }
            found.insert(host)
        }
        return found
    }

    // MARK: - Fontes

    /// Arquivos de texto que valem a pena ler numa pasta de ambiente Docker.
    public static func isConfigFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasPrefix(".env") || name == "hosts" { return true }
        return ["conf", "yml", "yaml", "env", "ini", "json"].contains(url.pathExtension.lowercased())
    }

    static let skippedFolders: Set<String> = ["node_modules", "vendor", ".git", "storage", "cache", "logs", "data", "mysql", "mariadb", "postgres", "db"]

    /// Lê arquivos de configuração de uma pasta, sem descer em dependências e dados.
    public mutating func scanFolder(_ folder: URL, source: String, maxDepth: Int = 4, maxFiles: Int = 400,
                                    isWanted: (URL) -> Bool = RegisteredHosts.isConfigFile) {
        let fm = FileManager.default
        var queue: [(URL, Int)] = [(folder, 0)]
        var read = 0
        while let (dir, depth) = queue.first, read < maxFiles {
            queue.removeFirst()
            guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: []) else { continue }
            for url in entries.sorted(by: { $0.path < $1.path }) {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true {
                    if depth < maxDepth, !Self.skippedFolders.contains(url.lastPathComponent.lowercased()) { queue.append((url, depth + 1)) }
                    continue
                }
                guard isWanted(url), (values?.fileSize ?? 0) < 1_000_000,
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                read += 1
                scan(text: text, source: source)
            }
        }
    }

    /// /etc/hosts e os backups dele (hosts.backup-…), que guardam os nomes do ambiente antigo.
    public mutating func scanHostsFiles(in etc: URL = URL(fileURLWithPath: "/etc")) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: etc.path)) ?? []
        for name in names.sorted() where name == "hosts" || name.hasPrefix("hosts.") || name.hasPrefix("hosts-") {
            guard let text = try? String(contentsOf: etc.appendingPathComponent(name), encoding: .utf8) else { continue }
            scan(text: text, source: name == "hosts" ? "/etc/hosts" : "backup do /etc/hosts")
        }
    }

    /// Últimos acessos de cada projeto no Apache (o fim de generated/logs/*-access.log): nomes pedidos
    /// (host=…) e páginas de origem. Mostra subdomínios que o curinga atende, como status.cartilha.lab.
    public mutating func scanAccessLogs(in folder: URL, tailBytes: Int = 512 * 1024) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names.sorted() where name.hasSuffix("-access.log") {
            guard let handle = try? FileHandle(forReadingFrom: folder.appendingPathComponent(name)) else { continue }
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toFileOffset: size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0)
            guard let data = try? handle.readToEnd() else { continue }
            scan(text: String(decoding: data, as: UTF8.self), source: "acessos no Apache")
        }
    }

    /// Código de cada projeto (links, rotas, configs), sem descer em dependências.
    public mutating func scanProjectCode(_ projects: [Project]) {
        for project in projects {
            scanFolder(project.folderURL, source: "código de \(project.name)", maxDepth: 3, maxFiles: 300, isWanted: Self.isCodeFile)
        }
    }

    static func isCodeFile(_ url: URL) -> Bool {
        if isConfigFile(url) || url.lastPathComponent == ".htaccess" { return true }
        return ["php", "html", "htm", "js", "ts", "vue", "twig"].contains(url.pathExtension.lowercased())
    }

    /// .env e compose da raiz de cada projeto (ex.: APP_URL=https://www.connect.lab).
    public mutating func scanProjectFiles(_ projects: [Project]) {
        let fm = FileManager.default
        for project in projects {
            guard let names = try? fm.contentsOfDirectory(atPath: project.path) else { continue }
            for name in names where name.hasPrefix(".env") || name.hasPrefix("docker-compose") || name.hasPrefix("compose.") {
                guard let text = try? String(contentsOf: project.folderURL.appendingPathComponent(name), encoding: .utf8) else { continue }
                // .env, .env.local, .env.backup-… contam como uma fonte só.
                scan(text: text, source: "\(name.hasPrefix(".env") ? ".env" : name) de \(project.name)")
            }
        }
    }
}

extension DockerEnvironment {
    /// Variáveis de ambiente de todos os containers (inclusive parados), procurando nomes .lab.
    public func registeredHostsInContainers() async -> RegisteredHosts {
        var result = RegisteredHosts()
        guard let docker = dockerPath,
              let list = try? await runner.run(docker, ["ps", "--all", "--format", "{{.Names}}"]), list.succeeded else { return result }
        let names = list.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard !names.isEmpty,
              let inspect = try? await runner.run(docker, ["inspect", "--format", "{{.Name}}\t{{json .Config.Env}}\t{{json .Config.Labels}}"] + names),
              inspect.succeeded else { return result }
        for line in inspect.stdout.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let container = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            result.scan(text: parts[1], source: "container \(container)")
        }
        return result
    }
}

extension ProjectService {
    /// Junta todas as fontes. Pode levar alguns segundos (lê pastas e chama o Docker).
    public func registeredHosts(etc: URL = URL(fileURLWithPath: "/etc")) async -> RegisteredHosts {
        var result = RegisteredHosts()
        result.scanHostsFiles(in: etc)
        result.scanProjectFiles(projects)
        result.scanProjectCode(projects)
        result.scanAccessLogs(in: paths.logsDirectory)
        let docker = self.docker
        if let environments = try? await docker.allComposeProjects() {
            for environment in environments where environment.name != "codelab" {
                guard let folder = environment.workingDirectory, FileManager.default.fileExists(atPath: folder) else { continue }
                result.scanFolder(URL(fileURLWithPath: folder, isDirectory: true), source: "ambiente \(environment.name)")
            }
        }
        result.merge(await docker.registeredHostsInContainers())
        return result
    }
}
