import Foundation

/// Procura o que já existe e pode virar (ou já é) subdomínio de um projeto:
/// - endereços *.<projeto>.lab que outro projeto já atende (ex.: talk.connect.lab, do projeto talk);
/// - subpastas do projeto que parecem um site ou repositório próprio (api/, admin/…), como sugestão.
public enum SubdomainDiscovery {
    /// Um endereço <algo>.<projeto>.lab atendido por outro projeto (domínio extra).
    public struct Taken: Identifiable, Hashable, Sendable {
        public var id: String { host }
        public let host: String
        public let owner: String
    }

    /// Uma subpasta que pode virar subdomínio.
    public struct Suggestion: Identifiable, Hashable, Sendable {
        public var id: String { name }
        /// Nome sugerido para o subdomínio (api → api.<projeto>.lab).
        public let name: String
        /// Pasta a servir, relativa à pasta do projeto (ex.: api/public).
        public let folder: String
        /// Por que a pasta foi sugerida, para mostrar na tela.
        public let reason: String
        public let isGitRepository: Bool

        public var subdomain: Subdomain { Subdomain(name: name, kind: .folder, target: folder) }
    }

    /// Um endereço <algo>.<projeto>.lab que aparece registrado no Mac (hosts, configs antigas, .env,
    /// containers) mas não tem configuração própria no CodeLab: hoje ele cai no curinga do projeto.
    public struct Registered: Identifiable, Hashable, Sendable {
        public var id: String { host }
        public let host: String
        /// O começo do nome: erp em erp.connect.lab.
        public let name: String
        public let sources: [String]
    }

    public static func registered(for project: Project, in projects: [Project], hosts: RegisteredHosts) -> [Registered] {
        let suffix = "." + project.domain
        let configured = Set(project.subdomainHosts + ["www" + suffix])
        let other = Set(taken(for: project, in: projects).map(\.host))
        return hosts.sources
            .filter { $0.key.hasSuffix(suffix) && !configured.contains($0.key) && !other.contains($0.key) }
            .map { Registered(host: $0.key, name: String($0.key.dropLast(suffix.count)), sources: $0.value.sorted()) }
            .sorted { $0.host < $1.host }
    }

    public static func taken(for project: Project, in projects: [Project]) -> [Taken] {
        let suffix = "." + project.domain
        return projects
            .filter { $0.id != project.id }
            .flatMap { other in (other.extraDomains ?? []).filter { $0.hasSuffix(suffix) }.map { Taken(host: $0, owner: other.name) } }
            .sorted { $0.host < $1.host }
    }

    /// Pastas de código e de framework que nunca são um site à parte.
    static let ignored: Set<String> = [
        "public", "public_html", "web", "htdocs", "www", "vendor", "node_modules", "storage", "bootstrap", "config",
        "database", "resources", "routes", "tests", "test", "app", "src", "lib", "var", "tmp", "cache", "logs",
        "assets", "css", "js", "img", "images", "fonts", "uploads", "dist", "build", "docs", "scripts", "bin",
        "wp-admin", "wp-content", "wp-includes", "includes", "inc", "templates", "views", "lang", "migrations",
    ]

    public static func suggestions(for project: Project, in projects: [Project]) -> [Suggestion] {
        guard !project.isDockerApp else { return [] }
        let fm = FileManager.default
        let root = project.folderURL
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        let used = Set((project.subdomains ?? []).flatMap { [$0.name, $0.target] })
        let otherProjectPaths = Set(projects.filter { $0.id != project.id }.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        let servedRoot = URL(fileURLWithPath: project.documentRootPath).standardizedFileURL.path
        let taken = Set(taken(for: project, in: projects).map(\.host))

        var result: [Suggestion] = []
        for url in entries {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            let folderName = url.lastPathComponent
            guard !ignored.contains(folderName.lowercased()) else { continue }
            let path = url.standardizedFileURL.path
            // Já é outro projeto do CodeLab, ou é a própria pasta pública do site principal.
            guard !otherProjectPaths.contains(path), path != servedRoot else { continue }
            let name = ProjectName.suggestion(from: folderName)
            guard (try? Subdomain.validate(name: name)) != nil, !taken.contains("\(name).\(project.domain)") else { continue }

            let isGit = fm.fileExists(atPath: url.appendingPathComponent(".git").path)
            let docroot = FileBrowser.detectDocumentRoot(in: url)
            let hasIndex = ["index.php", "index.html", "index.htm"].contains { fm.fileExists(atPath: url.appendingPathComponent($0).path) }
            guard isGit || !docroot.isEmpty || hasIndex else { continue }
            let folder = docroot.isEmpty ? folderName : "\(folderName)/\(docroot)"
            let absolute = project.resolveFolder(folder)
            guard !used.contains(name), !used.contains(absolute) else { continue }

            var reasons: [String] = []
            if isGit { reasons.append("repositório Git") }
            if !docroot.isEmpty { reasons.append("pasta \(docroot)/ com index") } else if hasIndex { reasons.append("tem index") }
            result.append(Suggestion(name: name, folder: folder, reason: reasons.joined(separator: ", "), isGitRepository: isGit))
        }
        return result.sorted { $0.name < $1.name }
    }
}
