import Foundation

public enum PHPVersion: String, Codable, CaseIterable, Identifiable, Sendable {
    case php81 = "8.1"
    case php82 = "8.2"
    case php83 = "8.3"
    case php84 = "8.4"

    public static let `default`: PHPVersion = .php83

    public var id: String { rawValue }
    /// Nome do serviço no compose.yaml.
    public var serviceName: String { "php" + rawValue.replacingOccurrences(of: ".", with: "") }
    public var label: String { "PHP \(rawValue)" }
}

/// Onde fica a pasta pública do site dentro do projeto.
public enum DocumentRootLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case publicFolder = "public"
    case projectRoot = ""

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .publicFolder: return "Pasta public/ (Laravel, Symfony…)"
        case .projectRoot: return "Raiz do projeto (WordPress, PHP simples…)"
        }
    }
}

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Nome curto, usado no domínio: <nome>.lab
    public var name: String
    /// Caminho absoluto da pasta do projeto.
    public var path: String
    /// Subpasta servida pelo Apache, relativa a `path`. Vazio = a própria pasta.
    public var documentRoot: String
    public var phpVersion: PHPVersion
    /// Nome do banco no MariaDB, quando o projeto tem um.
    public var database: String?
    public var createdAt: Date
    /// Projeto com ambiente Docker próprio (ex.: Moves, Connect): o Apache só encaminha para cá,
    /// por exemplo http://moves-app-1:80. Nesse caso o CodeLab não cria container de PHP.
    public var upstream: String?
    /// Rede Docker em que o container do projeto está (o Apache do CodeLab entra nela).
    public var dockerNetwork: String?
    /// Encaminha conexões WebSocket (ex.: talk.connect.lab).
    public var websocket: Bool?
    /// Domínios a mais, fora do padrão <nome>.lab (ex.: talk.connect.lab).
    public var extraDomains: [String]?
    /// <nome>.lab redireciona para www.<nome>.lab (apps que só respondem no www, como o Realizze).
    public var preferWWW: Bool?

    public var isDockerApp: Bool { upstream != nil }

    public init(
        id: UUID = UUID(),
        name: String,
        path: String,
        documentRoot: String,
        phpVersion: PHPVersion = .default,
        database: String? = nil,
        createdAt: Date = Date(),
        upstream: String? = nil,
        dockerNetwork: String? = nil,
        websocket: Bool? = nil,
        extraDomains: [String]? = nil
    ) {
        self.extraDomains = extraDomains
        self.upstream = upstream
        self.dockerNetwork = dockerNetwork
        self.websocket = websocket
        self.id = id
        self.name = name
        self.path = path
        self.documentRoot = documentRoot
        self.phpVersion = phpVersion
        self.database = database
        self.createdAt = createdAt
    }

    public var domain: String { "\(name).lab" }
    public var aliases: [String] { ["www.\(name).lab", "*.\(name).lab"] + (extraDomains ?? []) }
    /// Todos os nomes que o certificado HTTPS precisa cobrir.
    public var certificateHosts: [String] { [domain] + aliases }
    /// Projetos com domínios extras carregam antes no Apache. Assim talk.connect.lab vence o *.connect.lab do Connect.
    public var hasPriority: Bool { !(extraDomains ?? []).isEmpty }
    public var folderURL: URL { URL(fileURLWithPath: path, isDirectory: true) }

    public var documentRootPath: String {
        documentRoot.isEmpty ? path : (path as NSString).appendingPathComponent(documentRoot)
    }

    /// Endereço do site. A porta só aparece quando não é a padrão (80/443).
    public func url(secure: Bool, httpPort: Int = 80, httpsPort: Int = 443) -> URL {
        URL(string: Self.address(host: domain, secure: secure, httpPort: httpPort, httpsPort: httpsPort))!
    }

    public static func address(host: String, secure: Bool, httpPort: Int = 80, httpsPort: Int = 443) -> String {
        let port = secure ? httpsPort : httpPort
        let isDefault = secure ? port == 443 : port == 80
        return "\(secure ? "https" : "http")://\(host)\(isDefault ? "" : ":\(port)")"
    }
}

public enum ExtraDomain {
    /// Aceita nomes como talk.connect.lab: minúsculas, números e hífens, terminando em .lab.
    public static func validate(_ host: String) throws {
        let pattern = #"^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+lab$"#
        guard host.count <= 253, host.range(of: pattern, options: .regularExpression) != nil else {
            throw CodeLabError.invalidProjectName("\(host) não é um domínio válido. Use algo como talk.connect.lab.")
        }
        let reserved = ["phpmyadmin.lab", "mail.lab", "mailpit.lab", "codelab.lab"]
        guard !reserved.contains(host) else {
            throw CodeLabError.invalidProjectName("\(host) é usado pelo CodeLab.")
        }
    }
}

public enum ProjectName {
    public static let reserved: Set<String> = ["www", "phpmyadmin", "mail", "codelab", "localhost", "httpd", "db", "dns", "mailpit", "php81", "php82", "php83", "php84"]

    /// Confere se o nome serve como domínio: letras minúsculas, números e hífens.
    public static func validate(_ name: String) throws {
        guard !name.isEmpty else {
            throw CodeLabError.invalidProjectName("Dê um nome ao projeto.")
        }
        guard name.count <= 40 else {
            throw CodeLabError.invalidProjectName("Use até 40 caracteres no nome.")
        }
        guard name.range(of: #"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$"#, options: .regularExpression) != nil else {
            throw CodeLabError.invalidProjectName("Use só letras minúsculas, números e hífens, sem hífen no começo ou no fim.")
        }
        guard !reserved.contains(name) else {
            throw CodeLabError.invalidProjectName("\(name) é reservado pelo CodeLab. Escolha outro nome.")
        }
    }

    /// Transforma um nome livre ("Loja da Ana") num nome válido ("loja-da-ana").
    public static func suggestion(from raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        var result = ""
        var lastWasHyphen = false
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(Character(scalar)) || ("0"..."9").contains(Character(scalar)) {
                result.unicodeScalars.append(scalar)
                lastWasHyphen = false
            } else if !lastWasHyphen && !result.isEmpty {
                result.append("-")
                lastWasHyphen = true
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        return String(result.prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// Nome do banco: loja-da-ana -> loja_da_ana_db (mesma convenção da v1).
    public static func databaseName(for name: String) -> String {
        name.replacingOccurrences(of: "-", with: "_") + "_db"
    }
}
