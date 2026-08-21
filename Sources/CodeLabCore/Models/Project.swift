import Foundation

public enum ProjectManagementStatus: String, Codable, Sendable {
    case managed
    case detected
}

public struct LocalProject: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    /// Base local domain, without `www`, for example `organic.lab`.
    public var domain: String
    public var rootPath: String
    public var documentRoot: String
    public var databaseName: String
    public var httpsEnabled: Bool
    public var gitEnabled: Bool
    public var managementStatus: ProjectManagementStatus = .detected
    public var faviconPath: String?
    /// Registered host labels under the base domain, for example ["api", "admin"].
    public var subdomains: [String]
    /// LAN access is opt-in. When enabled Apache exposes this project on networkPort.
    public var networkEnabled: Bool
    public var networkPort: Int?

    public var primaryDomain: String { "www.\(domain)" }
    public var primaryURL: String { "https://\(primaryDomain)" }
    public var subdomainHosts: [String] { subdomains.map { "\($0).\(domain)" } }

    public init(
        id: UUID = UUID(), name: String, domain: String, rootPath: String,
        documentRoot: String, databaseName: String, httpsEnabled: Bool,
        gitEnabled: Bool, managementStatus: ProjectManagementStatus = .detected,
        faviconPath: String? = nil, subdomains: [String] = [],
        networkEnabled: Bool = false, networkPort: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.domain = domain
        self.rootPath = rootPath
        self.documentRoot = documentRoot
        self.databaseName = databaseName
        self.httpsEnabled = httpsEnabled
        self.gitEnabled = gitEnabled
        self.managementStatus = managementStatus
        self.faviconPath = faviconPath
        self.subdomains = Self.normalizedSubdomains(subdomains)
        self.networkEnabled = networkEnabled
        self.networkPort = networkPort
    }

    public static func defaults(name: String, basePath: String) -> LocalProject {
        let normalized = ProjectName.normalized(name)
        return LocalProject(
            name: normalized,
            domain: "\(normalized).lab",
            rootPath: "\(basePath)/\(normalized)",
            documentRoot: "public",
            databaseName: "\(normalized)_db",
            httpsEnabled: true,
            gitEnabled: true,
            subdomains: [],
            networkEnabled: false,
            networkPort: nil
        )
    }

    public static func normalizedSubdomains(_ values: [String]) -> [String] {
        let valid = values
            .map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "www" }
            .filter {
                $0.range(of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#, options: .regularExpression) != nil
            }
        return Array(Set(valid)).sorted()
    }
}

public struct CodeLabProjectMetadata: Codable, Sendable {
    public var name: String
    public var domain: String
    public var database: String
    public var documentRoot: String
    public var https: Bool
    public var git: Bool
    public var managed: Bool
    public var version: Int
    public var subdomains: [String]?
    public var networkEnabled: Bool?
    public var networkPort: Int?

    public init(project: LocalProject) {
        name = project.name
        domain = project.domain
        database = project.databaseName
        documentRoot = project.documentRoot
        https = project.httpsEnabled
        git = project.gitEnabled
        managed = true
        version = 3
        subdomains = project.subdomains
        networkEnabled = project.networkEnabled
        networkPort = project.networkPort
    }
}

public struct ProjectAudit: Sendable {
    public let metadata: Bool
    public let git: Bool
    public let env: Bool
    public let database: Bool?
    public let certificate: Bool
    public let apacheVirtualHost: Bool

    public var missingCount: Int {
        [metadata, git, env, certificate, apacheVirtualHost].filter { !$0 }.count + ((database == false) ? 1 : 0)
    }

    public init(metadata: Bool, git: Bool, env: Bool, database: Bool?, certificate: Bool, apacheVirtualHost: Bool) {
        self.metadata = metadata
        self.git = git
        self.env = env
        self.database = database
        self.certificate = certificate
        self.apacheVirtualHost = apacheVirtualHost
    }
}
