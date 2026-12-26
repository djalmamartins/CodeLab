import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Compartilhamento na rede local: outros computadores (com o CodeLab Connect) abrem os projetos
/// liberados, como `status.cartilha.lab`, apontando esses nomes para o IP deste Mac.
///
/// Como funciona:
/// - O Apache ganha uma segunda entrada só para a rede (IP do Mac:47880 → 8080 e :47843 → 8443 no container).
///   O CodeLab Connect do outro computador escuta nas 80/443 dele e repassa para essas portas.
///   Só os vhosts dos projetos liberados escutam em 8080/8443, então phpMyAdmin, Mailpit e projetos
///   não liberados continuam só neste Mac.
/// - O app anuncia `_codelab._tcp` por Bonjour e responde numa porta própria (padrão 47801)
///   com a lista de nomes e o certificado raiz do HTTPS, só para computadores pareados com um código.
public enum LANShare {
    public static let bonjourType = "_codelab._tcp"
    public static let defaultPort = 47801
    /// Portas do Apache dentro do container que só a rede usa.
    public static let containerHTTPPort = 8080
    public static let containerHTTPSPort = 8443
    /// Portas no IP do Mac (ver CodeLabSettings.lanHTTPPort).
    public static let defaultLANHTTPPort = 47880
    public static let defaultLANHTTPSPort = 47843
    /// Portas do Apache (8080/8443) publicadas só em 127.0.0.1. O próprio CodeLab escuta nos IPs da rede
    /// (47880/47843) e repassa para cá: o Docker Desktop não publica portas num IP específico da rede.
    public static let internalHTTPPort = 47980
    public static let internalHTTPSPort = 47943
    public static let protocolVersion = 2
}

// MARK: - Endereço deste Mac na rede

public enum LANAddress {
    /// IPv4 privado da interface principal (Wi-Fi ou cabo). Prefere en0/en1 (Mac) e eth/wlan (Linux);
    /// ignora loopback, pontes do Docker e VPNs.
    public static func primaryIPv4() -> String? {
        best(from: interfaces())
    }

    public static func best(from interfaces: [(name: String, address: String)]) -> String? {
        ordered(from: interfaces).first
    }

    /// Todos os IPv4 privados, o principal primeiro. Um Mac com cabo e Wi-Fi tem dois, e o outro
    /// computador pode achar qualquer um deles pelo Bonjour.
    public static func allPrivateIPv4() -> [String] {
        ordered(from: interfaces())
    }

    public static func ordered(from interfaces: [(name: String, address: String)]) -> [String] {
        // O Tailscale aparece numa interface utun (que é ignorada para outras VPNs) com IP 100.64.0.0/10.
        let usable = interfaces.filter {
            isTailscale($0.address) || (isPrivate($0.address) && !ignored($0.name))
        }
        func rank(_ item: (name: String, address: String)) -> Int {
            if isTailscale(item.address) { return 3 } // por último: a rede local vem primeiro
            if item.name == "en0" { return 0 }
            if item.name.hasPrefix("en") || item.name.hasPrefix("eth") || item.name.hasPrefix("wl") { return 1 }
            return 2
        }
        var seen = Set<String>()
        return usable.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
            .map(\.address).filter { seen.insert($0).inserted }
    }

    static func ignored(_ name: String) -> Bool {
        ["lo", "bridge", "docker", "br-", "veth", "vmenet", "utun", "awdl", "llw", "anpi", "gif", "stf", "ap"]
            .contains { name.hasPrefix($0) }
    }

    /// Endereço do Tailscale (100.64.0.0/10): rede privada entre os aparelhos da conta, para abrir os
    /// projetos de fora de casa. Nada fica aberto na internet.
    public static func isTailscale(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        return parts[0] == 100 && (64...127).contains(parts[1])
    }

    /// 10/8, 172.16/12 e 192.168/16. Só esses: o compartilhamento não é para a internet.
    public static func isPrivate(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch (parts[0], parts[1]) {
        case (10, _): return true
        case (172, 16...31): return true
        case (192, 168): return true
        default: return false
        }
    }

    static func interfaces() -> [(name: String, address: String)] {
        var result: [(String, String)] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & Int32(IFF_UP) != 0, flags & Int32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let length = socklen_t(MemoryLayout<sockaddr_in>.size)
            guard getnameinfo(addr, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            result.append((String(cString: entry.pointee.ifa_name), String(cString: host)))
        }
        return result
    }
}

// MARK: - O que o cliente recebe

public struct LANShareManifest: Codable, Equatable, Sendable {
    /// Nome deste Mac, mostrado no cliente.
    public var server: String
    public var address: String?
    /// Só o IP principal (clientes 2.5.0 usam este campo com lanHTTPPort/lanHTTPSPort).
    public var addresses: [String]?
    /// Cada IP do Mac com as portas publicadas nele (cabo e Wi-Fi têm portas diferentes). O cliente
    /// usa o IP que respondeu a ele.
    public var endpoints: [Endpoint]?
    /// Acesso remoto ligado: por onde o outro computador entra na mesma rede privada.
    public var remote: Remote?

    public struct Remote: Codable, Equatable, Sendable {
        public var address: String?
        public var network: String?
        public var controlURL: String?

        public init(address: String?, network: String?, controlURL: String?) {
            self.address = address
            self.network = network
            self.controlURL = controlURL
        }
    }

    public struct Endpoint: Codable, Equatable, Sendable {
        public var address: String
        public var httpPort: Int
        public var httpsPort: Int

        public init(address: String, httpPort: Int, httpsPort: Int) {
            self.address = address
            self.httpPort = httpPort
            self.httpsPort = httpsPort
        }
    }
    /// Portas dos endereços (as do Mac: 80/443 ou as alternativas dos Ajustes). O cliente escuta nelas.
    public var httpPort: Int
    public var httpsPort: Int
    /// Portas no IP do Mac para onde o cliente repassa as conexões.
    public var lanHTTPPort: Int
    public var lanHTTPSPort: Int
    /// Nomes que o cliente aponta para `address` no arquivo hosts.
    public var hosts: [String]
    /// Projetos liberados, para o cliente mostrar a lista com links.
    public var projects: [SharedProject]
    /// Certificado raiz do mkcert (só o público, nunca a chave), para o HTTPS abrir sem aviso.
    public var certificateAuthority: String?

    public struct SharedProject: Codable, Equatable, Sendable {
        public var name: String
        public var url: String
        /// Endereços dos subdomínios e domínios extras do projeto (https://status.cartilha.lab…).
        public var subdomains: [String]?
        /// Logins de teste (Connect 2.5.3+). `url` é o endereço onde cada um vale.
        public var logins: [Login]?

        public init(name: String, url: String, subdomains: [String]? = nil, logins: [Login]? = nil) {
            self.name = name
            self.url = url
            self.subdomains = subdomains
            self.logins = logins
        }
    }

    public struct Login: Codable, Equatable, Sendable {
        public var label: String
        public var url: String
        public var user: String
        public var password: String
        public var note: String?

        public init(label: String, url: String, user: String, password: String, note: String? = nil) {
            self.label = label
            self.url = url
            self.user = user
            self.password = password
            self.note = note
        }
    }

    public init(server: String, address: String?, httpPort: Int, httpsPort: Int,
                lanHTTPPort: Int = LANShare.defaultLANHTTPPort, lanHTTPSPort: Int = LANShare.defaultLANHTTPSPort,
                hosts: [String], projects: [SharedProject], certificateAuthority: String?, endpoints: [Endpoint]? = nil) {
        self.server = server
        self.address = address
        self.endpoints = endpoints
        self.addresses = endpoints?.first.map { [$0.address] }
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.lanHTTPPort = lanHTTPPort
        self.lanHTTPSPort = lanHTTPSPort
        self.hosts = hosts
        self.projects = projects
        self.certificateAuthority = certificateAuthority
    }

    /// Monta a lista a partir dos projetos liberados. Curingas (*.connect.lab) não cabem no arquivo hosts,
    /// então entram os nomes conhecidos: principal, www, domínios extras, subdomínios e os já registrados.
    public static func make(server: String, address: String?, settings: CodeLabSettings, projects: [Project],
                            registered: RegisteredHosts, hasCertificate: (Project) -> Bool,
                            certificateAuthority: String?, endpoints: [Endpoint] = []) -> LANShareManifest {
        let shared = projects.filter(\.isSharedOnLAN).sorted { $0.name < $1.name }
        var hosts: [String] = []
        var list: [SharedProject] = []
        for project in shared {
            let found = SubdomainDiscovery.registered(for: project, in: projects, hosts: registered).map(\.host)
            let main = project.preferWWW == true ? "www.\(project.domain)" : project.domain
            var others: [String] = []
            // Endereços dos logins de teste que são deste projeto (ex.: professor.cartilha.lab só pelo curinga).
            let loginHosts = (project.testLogins ?? []).compactMap(\.host).filter { host in
                host.hasSuffix(".\(project.domain)") || (project.extraDomains ?? []).contains(host)
            }
            for host in [project.domain, "www.\(project.domain)"] + (project.extraDomains ?? []) + project.subdomainHosts + found + loginHosts
            where !host.contains("*") && !hosts.contains(host) {
                hosts.append(host)
                if host != project.domain && host != "www.\(project.domain)" { others.append(host) }
            }
            let secure = hasCertificate(project)
            func url(_ host: String) -> String {
                Project.address(host: host, secure: secure, httpPort: settings.httpPort, httpsPort: settings.httpsPort)
            }
            let logins = (project.testLogins ?? []).map { login in
                Login(label: login.label, url: url(login.host ?? main), user: login.user, password: login.password, note: login.note)
            }
            list.append(SharedProject(name: project.name, url: url(main),
                                      subdomains: others.isEmpty ? nil : others.sorted().map(url),
                                      logins: logins.isEmpty ? nil : logins))
        }
        return LANShareManifest(server: server, address: address, httpPort: settings.httpPort, httpsPort: settings.httpsPort,
                                lanHTTPPort: settings.effectiveLANHTTPPort, lanHTTPSPort: settings.effectiveLANHTTPSPort,
                                hosts: hosts, projects: list, certificateAuthority: certificateAuthority,
                                endpoints: endpoints.isEmpty ? nil : endpoints)
    }
}

// MARK: - Pareamento

/// Um computador que já digitou o código e pode pedir a lista.
public struct PairedDevice: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var token: String
    public var pairedAt: Date
    public var lastSeen: Date?
    public var lastAddress: String?

    public init(id: UUID = UUID(), name: String, token: String, pairedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.token = token
        self.pairedAt = pairedAt
    }
}

/// Código de 6 dígitos que vale por 10 minutos, para um computador só, com no máximo 5 tentativas erradas.
public struct PairingCode: Codable, Equatable, Sendable {
    public let code: String
    public let expiresAt: Date
    public var failedAttempts = 0

    public static let lifetime: TimeInterval = 600
    public static let maxAttempts = 5

    public init(code: String, expiresAt: Date) {
        self.code = code
        self.expiresAt = expiresAt
    }

    public static func generate(now: Date = Date()) -> PairingCode {
        var generator = SystemRandomNumberGenerator()
        let number = Int.random(in: 0..<1_000_000, using: &generator)
        return PairingCode(code: String(format: "%06d", number), expiresAt: now.addingTimeInterval(lifetime))
    }

    public func isValid(at now: Date) -> Bool { now < expiresAt && failedAttempts < Self.maxAttempts }
}

/// Guarda os computadores pareados (lan-devices.json, só o dono lê) e o código da vez.
/// O código também fica em lan-pairing-code.json (só o dono lê), para o `codelab-cli pair-code` poder gerar
/// um com o app aberto e a tela bloqueada: o app lê o arquivo quando alguém tenta parear.
public final class LANPairing: @unchecked Sendable {
    private let lock = NSLock()
    private let file: JSONFile<[PairedDevice]>
    private let codeFile: JSONFile<PairingCode>
    private var devicesStorage: [PairedDevice]
    private var codeStorage: PairingCode?
    private var dirty = false

    public init(file: URL) {
        self.file = JSONFile(url: file)
        codeFile = JSONFile(url: file.deletingLastPathComponent().appendingPathComponent("lan-pairing-code.json"))
        devicesStorage = (try? self.file.load()) ?? []
    }

    public var devices: [PairedDevice] { lock.withLock { devicesStorage } }
    var fileURL: URL { file.url }

    /// Código atual, se ainda vale.
    public func currentCode(now: Date = Date()) -> PairingCode? {
        lock.withLock {
            loadCodeFromDisk()
            guard let code = codeStorage, code.isValid(at: now) else { return nil }
            return code
        }
    }

    @discardableResult
    public func newCode(now: Date = Date()) -> PairingCode {
        lock.withLock {
            let code = PairingCode.generate(now: now)
            codeStorage = code
            saveCode()
            return code
        }
    }

    public func cancelCode() {
        lock.withLock {
            codeStorage = nil
            saveCode()
        }
    }

    /// O arquivo manda: um código gerado por outro processo (o codelab-cli) vale no lugar do que está
    /// na memória, e as tentativas erradas ficam gravadas junto.
    private func loadCodeFromDisk() {
        codeStorage = try? codeFile.load()
    }

    private func saveCode() {
        if let code = codeStorage {
            try? codeFile.save(code)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: codeFile.url.path)
        } else {
            try? FileManager.default.removeItem(at: codeFile.url)
        }
    }

    public enum PairResult: Equatable, Sendable {
        case paired(PairedDevice)
        case wrongCode
        case noCode
    }

    /// Confere o código. Certo: cria o token e invalida o código. Errado: conta a tentativa.
    public func pair(code: String, deviceName: String, address: String?, now: Date = Date()) -> PairResult {
        lock.withLock {
            loadCodeFromDisk()
            guard var current = codeStorage, current.isValid(at: now) else {
                codeStorage = nil
                saveCode()
                return .noCode
            }
            guard Self.constantTimeEquals(code.trimmingCharacters(in: .whitespaces), current.code) else {
                current.failedAttempts += 1
                codeStorage = current.isValid(at: now) ? current : nil
                saveCode()
                return .wrongCode
            }
            codeStorage = nil
            saveCode()
            let name = Self.cleanName(deviceName)
            var device = PairedDevice(name: name, token: Self.newToken(), pairedAt: now)
            device.lastSeen = now
            device.lastAddress = address
            devicesStorage.append(device)
            persist()
            return .paired(device)
        }
    }

    /// Computador dono deste token, já marcando quando apareceu.
    public func device(forToken token: String, address: String?, now: Date = Date()) -> PairedDevice? {
        lock.withLock {
            guard !token.isEmpty,
                  let index = devicesStorage.firstIndex(where: { Self.constantTimeEquals($0.token, token) }) else { return nil }
            let previous = devicesStorage[index].lastSeen
            devicesStorage[index].lastSeen = now
            devicesStorage[index].lastAddress = address
            // Não grava o arquivo a cada consulta (o cliente pergunta a cada 30 s): só quando muda algo visível.
            if previous == nil || now.timeIntervalSince(previous ?? now) > 3600 { persist() }
            return devicesStorage[index]
        }
    }

    public func remove(_ id: UUID) {
        lock.withLock {
            devicesStorage.removeAll { $0.id == id }
            persist()
        }
    }

    private func persist() {
        try? file.save(devicesStorage)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.url.path)
    }

    static func newToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &generator)) }.joined()
    }

    static func cleanName(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let name = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Computador" : String(name.prefix(64))
    }

    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var difference: UInt8 = 0
        for i in 0..<x.count { difference |= x[i] ^ y[i] }
        return difference == 0
    }
}

// MARK: - HTTP mínimo

public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }

    public static let maxSize = 64 * 1024

    public enum ParseResult: Equatable, Sendable {
        case complete(HTTPRequest)
        case incomplete
        case invalid
    }

    /// Lê uma requisição HTTP/1.1. Cabeçalhos com nome em minúsculas.
    public static func parse(_ data: Data) -> ParseResult {
        guard data.count <= maxSize else { return .invalid }
        let separator = Data("\r\n\r\n".utf8)
        guard let end = data.range(of: separator) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1.") else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard length >= 0 else { return .invalid }
        let bodyStart = end.upperBound
        guard data.count - (bodyStart - data.startIndex) >= length else { return .incomplete }
        let body = data[bodyStart..<(bodyStart + length)]
        return .complete(HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers, body: Data(body)))
    }
}

public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var body: Data
    public var contentType: String

    public init(status: Int, body: Data, contentType: String = "application/json; charset=utf-8") {
        self.status = status
        self.body = body
        self.contentType = contentType
    }

    public static func json<T: Encodable>(_ value: T, status: Int = 200) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return HTTPResponse(status: status, body: (try? encoder.encode(value)) ?? Data("{}".utf8))
    }

    public static func error(_ status: Int, _ message: String) -> HTTPResponse {
        json(["error": message], status: status)
    }

    public var serialized: Data {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                      405: "Method Not Allowed", 409: "Conflict", 429: "Too Many Requests"][status] ?? "Error"
        var data = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        return data
    }
}

// MARK: - Respostas

/// Responde ao CodeLab Connect. Não depende de rede: o servidor (LANShareServer) só entrega os bytes.
public struct LANShareHandler: Sendable {
    public let serverName: String
    public let pairing: LANPairing
    /// Lista atual. É chamada a cada pedido, então já reflete projetos liberados agora há pouco.
    public let manifest: @Sendable () async -> LANShareManifest

    public init(serverName: String, pairing: LANPairing, manifest: @escaping @Sendable () async -> LANShareManifest) {
        self.serverName = serverName
        self.pairing = pairing
        self.manifest = manifest
    }

    struct Hello: Codable { let app: String; let server: String; let version: Int; let codelab: String }
    struct PairBody: Codable { let code: String; let device: String }
    struct PairReply: Codable { let token: String; let device: UUID; let manifest: LANShareManifest }

    public func respond(to request: HTTPRequest, from address: String?) async -> HTTPResponse {
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        switch (request.method, path) {
        case ("GET", "/v1/hello"):
            return .json(Hello(app: "CodeLab", server: serverName, version: LANShare.protocolVersion, codelab: CodeLabVersion.current))

        case ("POST", "/v1/pair"):
            guard let body = try? JSONDecoder().decode(PairBody.self, from: request.body) else {
                return .error(400, "Pedido inválido.")
            }
            switch pairing.pair(code: body.code, deviceName: body.device, address: address) {
            case .paired(let device):
                return .json(PairReply(token: device.token, device: device.id, manifest: await manifest()))
            case .wrongCode:
                return .error(403, "Código errado. Confira o código no CodeLab do Mac.")
            case .noCode:
                return .error(409, "Não há código ativo. No Mac, abra CodeLab › Ajustes › Rede local e clique em Parear um computador.")
            }

        case ("GET", "/v1/manifest"):
            let auth = request.headers["authorization"] ?? ""
            let token = auth.hasPrefix("Bearer ") ? String(auth.dropFirst(7)) : ""
            guard pairing.device(forToken: token, address: address) != nil else {
                return .error(401, "Este computador não está mais pareado com o CodeLab.")
            }
            return .json(await manifest())

        case (_, "/v1/hello"), (_, "/v1/pair"), (_, "/v1/manifest"):
            return .error(405, "Método não aceito.")
        default:
            return .error(404, "Não encontrado.")
        }
    }
}
