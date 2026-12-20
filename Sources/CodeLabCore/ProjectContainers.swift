import Foundation

/// Cada projeto roda num container de PHP próprio, com o nome do projeto (o nome da pasta).
/// Este arquivo gera generated/projects.compose.yaml a partir da lista de projetos.
public enum ProjectContainers {
    /// Entrada da rede local: o Docker publica IP do Mac:47880/47843 → 8080/8443 do Apache.
    public struct LANBinding: Equatable, Sendable {
        /// Todos os IPs privados do Mac (cabo e Wi-Fi podem estar ligados ao mesmo tempo).
        public var addresses: [String]
        public var httpPort: Int
        public var httpsPort: Int

        public init(addresses: [String], httpPort: Int, httpsPort: Int) {
            self.addresses = addresses
            self.httpPort = httpPort
            self.httpsPort = httpsPort
        }

        public init(address: String, httpPort: Int, httpsPort: Int) {
            self.init(addresses: [address], httpPort: httpPort, httpsPort: httpsPort)
        }

        /// Uma porta diferente por IP: o Docker Desktop não publica a mesma porta em dois IPs do Mac
        /// (as duas passam pela mesma porta interna e colidem). O principal fica com 47880/47843,
        /// o segundo com 47881/47844, e assim por diante. O cliente recebe a lista e usa a do IP dele.
        public var endpoints: [LANShareManifest.Endpoint] {
            addresses.enumerated().map { index, address in
                .init(address: address, httpPort: httpPort + index, httpsPort: httpsPort + index)
            }
        }
    }

    public static func composeFile(for allProjects: [Project], lan: LANBinding? = nil) -> String {
        let projects = allProjects.filter { !$0.isDockerApp }
        let networks = Array(Set(allProjects.compactMap(\.dockerNetwork))).sorted()
        guard !projects.isEmpty || !networks.isEmpty || lan != nil else {
            return "# Gerado pelo CodeLab. Nenhum projeto ainda.\nservices: {}\n"
        }
        var lines = [
            "# Gerado pelo CodeLab: um container de PHP por projeto. Alterações manuais serão sobrescritas.",
            "services:",
        ]
        if !networks.isEmpty || lan != nil {
            lines.append("  httpd:")
        }
        if let lan {
            // Soma às portas do compose.yaml (que ficam em 127.0.0.1). Só no IP da rede local, nunca em 0.0.0.0.
            lines.append("    ports:")
            for endpoint in lan.endpoints {
                lines += [
                    "      - \(yamlQuoted("\(endpoint.address):\(endpoint.httpPort):\(LANShare.containerHTTPPort)"))",
                    "      - \(yamlQuoted("\(endpoint.address):\(endpoint.httpsPort):\(LANShare.containerHTTPSPort)"))",
                ]
            }
        }
        if !networks.isEmpty {
            // O Apache entra nas redes dos projetos que têm ambiente Docker próprio.
            // gw_priority mantém a rede do CodeLab como principal: as portas publicadas e o IP com que
            // o Mac chega aos sites (REMOTE_ADDR) não mudam a cada reinício.
            lines += ["    networks:", "      default:", "        gw_priority: 100"] + networks.map { "      \($0): {}" }
            lines += ["  mailpit:", "    networks:", "      default:", "        gw_priority: 100"] + networks.map { "      \($0):\n        aliases: [codelab-mailpit]" }
        }
        for project in projects.sorted(by: { $0.name < $1.name }) {
            lines += [
                "  \(project.name):",
                "    image: codelab-php:\(project.phpVersion.rawValue)",
                "    container_name: \(project.name)",
                "    hostname: \(project.name)",
                "    restart: unless-stopped",
                "    working_dir: \(yamlQuoted(project.path))",
                "    volumes:",
                "      - \(yamlQuoted("${CODELAB_PROJECTS_ROOT}:${CODELAB_PROJECTS_ROOT}"))",
                "    environment:",
                "      CODELAB_PROJECT: \(project.name)",
                "      CODELAB_DB_ROOT_PASSWORD: \(yamlQuoted("${CODELAB_DB_ROOT_PASSWORD:-root}"))",
                "    labels:",
                "      dev.codelab.project: \(project.name)",
                "    depends_on:",
                "      - db",
                "      - mailpit",
            ]
        }
        if !networks.isEmpty {
            lines += ["networks:"] + networks.map { "  \($0):\n    external: true" }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func yamlQuoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// Um ambiente docker compose que existe no Mac (do CodeLab ou não).
public struct ComposeProject: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let workingDirectory: String?
    public let containers: [ContainerInfo]

    public var runningCount: Int { containers.filter(\.isRunning).count }
    public var isRunning: Bool { runningCount > 0 }
}

public struct ContainerInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let image: String
    public let state: String
    public let status: String
    public let ports: String

    public var isRunning: Bool { state == "running" }
}

extension ComposeProject {
    /// Lê a saída de `docker ps -a --format '{{json .}}'`.
    public static func parse(_ output: String) -> [ComposeProject] {
        struct Row: Decodable {
            let Names: String
            let Image: String
            let State: String?
            let Status: String
            let Ports: String?
            let Labels: String?
        }
        let rows = output.split(separator: "\n").compactMap { try? JSONDecoder().decode(Row.self, from: Data($0.utf8)) }
        var groups: [String: (dir: String?, containers: [ContainerInfo])] = [:]
        for row in rows {
            let labels = parseLabels(row.Labels ?? "")
            let project = labels["com.docker.compose.project"] ?? "(avulsos)"
            let state = row.State ?? (row.Status.hasPrefix("Up") ? "running" : "exited")
            let info = ContainerInfo(name: row.Names, image: row.Image, state: state, status: row.Status, ports: row.Ports ?? "")
            var group = groups[project] ?? (labels["com.docker.compose.project.working_dir"], [])
            group.containers.append(info)
            groups[project] = group
        }
        return groups
            .map { ComposeProject(name: $0.key, workingDirectory: $0.value.dir, containers: $0.value.containers.sorted { $0.name < $1.name }) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func parseLabels(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in raw.split(separator: ",") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { result[parts[0]] = parts[1] }
        }
        return result
    }
}
