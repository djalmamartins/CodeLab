import Foundation

public struct CodeLabSettings: Codable, Equatable, Sendable {
    /// Pasta do Mac montada nos containers. Todo projeto precisa estar dentro dela.
    public var projectsRoot: String
    /// Local sugerido ao criar um projeto novo.
    public var defaultParentFolder: String
    /// Bundle id do editor usado pelo botão "Abrir no editor".
    public var editorBundleID: String
    public var dbRootPassword: String
    public var httpPort: Int
    public var httpsPort: Int
    public var dbPort: Int
    public var dnsPort: Int
    /// Quanto o Claude Code e o Codex podem fazer sem perguntar. Ausente em ajustes antigos.
    public var aiPermission: AIPermissionLevel?
    /// Compartilhar os projetos liberados com outros computadores da rede local. Ausente = desligado.
    public var lanSharing: Bool?
    /// Porta em que o CodeLab responde ao CodeLab Connect (pareamento e lista de domínios).
    public var lanSharePort: Int?

    /// Portas do Mac por onde a rede chega ao Apache. Altas de propósito: o Docker Desktop já ocupa
    /// *:80 e *:443 para o 127.0.0.1 do CodeLab, então 80/443 no IP da rede nunca dá. O CodeLab Connect
    /// do outro computador recebe estas portas e faz a ponte a partir das 80/443 dele.
    public var lanHTTPPort: Int?
    public var lanHTTPSPort: Int?

    /// Abrir os projetos liberados de fora da rede (Tailscale embutido). Ausente = desligado.
    public var remoteAccess: Bool?
    /// Servidor de coordenação próprio (Headscale). Ausente = Tailscale.
    public var remoteControlURL: String?

    public var isLANSharingEnabled: Bool { lanSharing == true }
    /// Usa as mesmas portas e os mesmos projetos liberados da rede local, então depende dela ligada.
    public var isRemoteAccessEnabled: Bool { isLANSharingEnabled && remoteAccess == true }
    public var effectiveLANHTTPPort: Int { lanHTTPPort ?? LANShare.defaultLANHTTPPort }
    public var effectiveLANHTTPSPort: Int { lanHTTPSPort ?? LANShare.defaultLANHTTPSPort }
    public var effectiveLANSharePort: Int { lanSharePort ?? LANShare.defaultPort }

    public var aiPermissionLevel: AIPermissionLevel { aiPermission ?? .ask }

    public init(
        projectsRoot: String = NSHomeDirectory(),
        defaultParentFolder: String = (NSHomeDirectory() as NSString).appendingPathComponent("Sites"),
        editorBundleID: String = "com.microsoft.VSCode",
        dbRootPassword: String = "root",
        // Portas alternativas para conviver com outros ambientes (o lab antigo usa 80, 443 e 3306).
        httpPort: Int = 8780,
        httpsPort: Int = 8743,
        dbPort: Int = 3317,
        dnsPort: Int = 1053
    ) {
        self.projectsRoot = projectsRoot
        self.defaultParentFolder = defaultParentFolder
        self.editorBundleID = editorBundleID
        self.dbRootPassword = dbRootPassword
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.dbPort = dbPort
        self.dnsPort = dnsPort
    }

    /// O local padrão só vale se estiver dentro da pasta que o Docker enxerga; senão, usa a própria pasta.
    public var isDefaultParentInsideRoot: Bool {
        let root = (projectsRoot as NSString).standardizingPath
        let parent = (defaultParentFolder as NSString).standardizingPath
        return parent == root || parent.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    public var effectiveParentFolder: String { isDefaultParentInsideRoot ? defaultParentFolder : projectsRoot }

    /// Conteúdo do .env lido pelo docker compose.
    public var dotEnv: String {
        """
        # Gerado pelo CodeLab. Mude pelos Ajustes do app.
        CODELAB_PROJECTS_ROOT=\(projectsRoot)
        CODELAB_DB_ROOT_PASSWORD=\(dbRootPassword)
        CODELAB_HTTP_PORT=\(httpPort)
        CODELAB_HTTPS_PORT=\(httpsPort)
        CODELAB_DB_PORT=\(dbPort)
        CODELAB_DNS_PORT=\(dnsPort)

        """
    }
}

/// Onde o CodeLab guarda seus arquivos.
public struct CodeLabPaths: Sendable {
    public let supportDirectory: URL

    public init(supportDirectory: URL) {
        self.supportDirectory = supportDirectory
    }

    /// ~/Library/Application Support/CodeLab
    public static var standard: CodeLabPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return CodeLabPaths(supportDirectory: base.appendingPathComponent("CodeLab", isDirectory: true))
    }

    public var environmentDirectory: URL { supportDirectory.appendingPathComponent("environment", isDirectory: true) }
    public var projectsFile: URL { supportDirectory.appendingPathComponent("projects.json") }
    public var settingsFile: URL { supportDirectory.appendingPathComponent("settings.json") }
    public var sitesDirectory: URL { environmentDirectory.appendingPathComponent("generated/sites", isDirectory: true) }
    public var certsDirectory: URL { environmentDirectory.appendingPathComponent("generated/certs", isDirectory: true) }
    public var logsDirectory: URL { environmentDirectory.appendingPathComponent("generated/logs", isDirectory: true) }
}

/// Lê e grava JSON de forma atômica.
public struct JSONFile<Value: Codable>: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: Data(contentsOf: url))
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
