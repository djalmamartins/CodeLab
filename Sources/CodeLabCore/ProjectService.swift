import Foundation

public struct NewProjectRequest: Sendable {
    public var name: String
    /// Pasta onde a pasta do projeto será criada (a pasta final é parentFolder/name).
    public var parentFolder: URL
    public var layout: DocumentRootLayout
    public var phpVersion: PHPVersion
    public var createDatabase: Bool

    public init(name: String, parentFolder: URL, layout: DocumentRootLayout = .publicFolder, phpVersion: PHPVersion = .default, createDatabase: Bool = true) {
        self.name = name
        self.parentFolder = parentFolder
        self.layout = layout
        self.phpVersion = phpVersion
        self.createDatabase = createDatabase
    }

    public var folder: URL { parentFolder.appendingPathComponent(name, isDirectory: true) }
}

/// Avisos que não impedem a operação (por exemplo, ambiente parado ou mkcert ausente).
public struct ApplyReport: Sendable {
    public var warnings: [String] = []
    public init() {}
}

/// Orquestra tudo o que acontece com um projeto: pasta, registro, certificado, Apache e banco.
public final class ProjectService: @unchecked Sendable {
    public let paths: CodeLabPaths
    public let runner: CommandRunning
    public private(set) var settings: CodeLabSettings
    public private(set) var projects: [Project]

    private let projectsFile: JSONFile<[Project]>
    private let settingsFile: JSONFile<CodeLabSettings>

    public init(paths: CodeLabPaths = .standard, runner: CommandRunning = ProcessRunner()) throws {
        self.paths = paths
        self.runner = runner
        projectsFile = JSONFile(url: paths.projectsFile)
        settingsFile = JSONFile(url: paths.settingsFile)
        settings = try settingsFile.load() ?? CodeLabSettings()
        projects = try projectsFile.load() ?? []
        projects.sort { $0.name < $1.name }
        refreshLANAddress()
    }

    public var docker: DockerEnvironment { DockerEnvironment(runner: runner, directory: paths.environmentDirectory) }
    public var certificates: CertificateManager { CertificateManager(runner: runner, certsDirectory: paths.certsDirectory) }
    public var system: SystemSetup { SystemSetup(runner: runner) }

    /// Devolve true quando os arquivos do ambiente mudaram (ex.: app atualizado); reiniciar aplica.
    @discardableResult
    public func installEnvironment(from template: URL) throws -> Bool {
        let changed = try EnvironmentInstaller(template: template, paths: paths).install(settings: settings)
        try writeProjectsCompose()
        return changed
    }

    /// Sobe o ambiente inteiro, com um container por projeto, e reaplica as configurações.
    public func startEnvironment() async throws -> ApplyReport {
        lanBlockedReason = await checkLANPorts()
        try writeProjectsCompose()
        try await docker.start()
        return try await syncAll()
    }

    /// Depois de uma atualização do CodeLab: para e recria todo o ambiente com a configuração nova, para
    /// nenhum container ficar com portas ou opções da versão anterior. Os projetos com ambiente Docker
    /// próprio (adotados) não são tocados.
    public func restartAfterUpdate() async throws -> ApplyReport {
        refreshLANAddress()
        lanBlockedReason = await checkLANPorts()
        try writeProjectsCompose()
        try await docker.recreateAll()
        return try await syncAll()
    }

    public func writeProjectsCompose() throws {
        try FileManager.default.createDirectory(at: paths.sitesDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ProjectContainers.composeFile(for: projects, lan: lanBinding)
            .write(to: docker.projectsComposeFile, atomically: true, encoding: .utf8)
    }

    // MARK: - Rede local

    /// IP deste Mac na rede local. Fica guardado para o app perceber quando ele muda (outro Wi-Fi, DHCP).
    public var lanAddress: String? { lanAddresses.first }
    /// Todos os IPs privados (o principal primeiro). Com cabo e Wi-Fi ligados há dois, e o Bonjour
    /// pode entregar qualquer um ao outro computador, então as portas são publicadas em todos.
    public private(set) var lanAddresses: [String] = []
    /// Para testes e para quem quer fixar o IP.
    public var lanAddressProvider: @Sendable () -> [String] = { LANAddress.allPrivateIPv4() }

    /// Com o compartilhamento ligado, a entrada da rede no Apache; sem ele (ou sem rede), nada.
    public var lanBinding: ProjectContainers.LANBinding? {
        guard settings.isLANSharingEnabled, lanBlockedReason == nil, !lanAddresses.isEmpty else { return nil }
        return .init(addresses: lanAddresses, httpPort: settings.effectiveLANHTTPPort, httpsPort: settings.effectiveLANHTTPSPort)
    }

    /// Por que o Docker recusou publicar o Apache no IP da rede (ex.: Docker Desktop sem
    /// "Allow privileged port forwarding"). Enquanto houver motivo, o Apache segue só em 127.0.0.1.
    public private(set) var lanBlockedReason: String?

    /// Testa, com um container descartável, se o Docker consegue publicar as portas internas da rede local
    /// (127.0.0.1:47980/47943). Assim um "ports are not available" nunca acontece no meio do `up`
    /// (que deixaria o Apache fora do ar).
    func checkLANPorts() async -> String? {
        guard settings.isLANSharingEnabled, let address = lanAddress, let dockerPath = docker.dockerPath else { return nil }
        // Já publicado (compartilhamento ligado e funcionando): as portas estão em uso pelo próprio Apache.
        let http = LANShare.internalHTTPPort, https = LANShare.internalHTTPSPort
        if let ports = try? await runner.run(dockerPath, ["port", "codelab-httpd-1"]), ports.succeeded,
           ports.stdout.contains("127.0.0.1:\(http)") {
            return nil
        }
        guard let image = try? await runner.run(dockerPath, ["inspect", "codelab-httpd-1", "--format", "{{.Image}}"]),
              image.succeeded else { return nil }
        let imageID = image.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !imageID.isEmpty else { return nil }
        let check = try? await runner.run(dockerPath, [
            "run", "--rm", "--name", "codelab-lan-check", "--entrypoint", "true",
            "-p", "127.0.0.1:\(http):80", "-p", "127.0.0.1:\(https):443", imageID,
        ])
        guard let check, !check.succeeded else { return nil }
        return Self.lanPortProblem(check.combinedOutput, address: address, ports: "\(http)/\(https)")
    }

    static func lanPortProblem(_ output: String, address: String, ports: String) -> String {
        if output.contains("address already in use") || output.contains("port is already allocated") {
            return "As portas \(ports) deste Mac já estão em uso (por outro programa ou pelo próprio Docker). Feche o que estiver usando e tente de novo."
        }
        return "O Docker não conseguiu abrir as portas \(ports) no IP da rede (\(address)): \(output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))"
    }

    /// O vhost do projeto escuta na rede só com o compartilhamento ligado e o projeto liberado.
    public func isShared(_ project: Project) -> Bool {
        settings.isLANSharingEnabled && project.isSharedOnLAN
    }

    /// Lê o IP atual. Devolve true quando mudou e é preciso aplicar de novo (syncAll).
    @discardableResult
    public func refreshLANAddress() -> Bool {
        let current = settings.isLANSharingEnabled ? lanAddressProvider() : []
        defer { lanAddresses = current }
        return current != lanAddresses
    }

    /// Lista que vai para os computadores pareados.
    /// Com o acesso remoto conectado, o endereço dele (100.x) entra por último, com as mesmas portas.
    public func lanManifest(serverName: String, registered: RegisteredHosts,
                            remote: RemoteAccessStatus = .off) async -> LANShareManifest {
        var ca: String?
        if certificates.isAvailable, let root = try? await certificates.caRoot() {
            // Só o certificado público. A chave (rootCA-key.pem) nunca sai do Mac.
            ca = try? String(contentsOf: root.appendingPathComponent("rootCA.pem"), encoding: .utf8)
        }
        let certs = certificates
        var endpoints = lanBinding?.endpoints ?? []
        if let address = remote.address, remote.state == .running, lanBinding != nil {
            endpoints.append(.init(address: address, httpPort: settings.effectiveLANHTTPPort, httpsPort: settings.effectiveLANHTTPSPort))
        }
        var manifest = LANShareManifest.make(
            server: serverName, address: lanAddress, settings: settings,
            projects: settings.isLANSharingEnabled ? projects : [],
            registered: registered,
            hasCertificate: { certs.hasCertificate(named: $0.name) },
            certificateAuthority: ca,
            endpoints: endpoints
        )
        if settings.isRemoteAccessEnabled {
            manifest.remote = .init(address: remote.address, network: remote.network, controlURL: settings.remoteControlURL)
        }
        return manifest
    }

    /// Portas que o acesso remoto repassa: o pareamento e o Apache dos projetos liberados. Mais nada.
    public var remoteForwards: [Int: Int] {
        [settings.effectiveLANSharePort: settings.effectiveLANSharePort,
         settings.effectiveLANHTTPPort: LANShare.internalHTTPPort,
         settings.effectiveLANHTTPSPort: LANShare.internalHTTPSPort]
    }

    public var remoteDirectory: URL { paths.supportDirectory.appendingPathComponent("remote", isDirectory: true) }

    public func setRemoteAccess(_ enabled: Bool, controlURL: String?) throws {
        var updated = settings
        updated.remoteAccess = enabled ? true : nil
        updated.remoteControlURL = controlURL
        try updateSettings(updated)
    }

    /// Liga ou desliga o compartilhamento e aplica (Apache e portas do Docker).
    /// Ligar testa as portas antes: se o Docker recusar, nada muda e o erro explica o que fazer.
    public func setLANSharing(_ enabled: Bool) async throws -> ApplyReport {
        let previous = settings
        var updated = settings
        updated.lanSharing = enabled ? true : nil
        try updateSettings(updated)
        refreshLANAddress()
        if enabled, let problem = await checkLANPorts() {
            try updateSettings(previous)
            refreshLANAddress()
            lanBlockedReason = nil
            throw CodeLabError.commandFailed(problem + "\n\nNada mudou: o compartilhamento continua desligado e os sites seguem no ar.")
        }
        lanBlockedReason = nil
        var report = try await syncAll()
        if enabled && lanAddress == nil {
            report.warnings.append("Este Mac não está conectado a uma rede local (Wi-Fi ou cabo). O compartilhamento começa quando ele estiver.")
        }
        return report
    }

    /// O container do projeto tem o nome do projeto, então não pode colidir com outro container do Docker.
    private func checkContainerName(_ name: String) async throws {
        if let owner = await docker.containerOwner(named: name), owner != "codelab" {
            throw CodeLabError.containerNameTaken(name: name, owner: owner)
        }
    }

    public func updateSettings(_ newValue: CodeLabSettings) throws {
        settings = newValue
        try settingsFile.save(newValue)
        if FileManager.default.fileExists(atPath: paths.environmentDirectory.path) {
            try EnvironmentInstaller(template: paths.environmentDirectory, paths: paths).writeDotEnv(settings: newValue)
        }
    }

    // MARK: - Projetos

    public func create(_ request: NewProjectRequest) async throws -> (Project, ApplyReport) {
        try ProjectName.validate(request.name)
        guard !projects.contains(where: { $0.name == request.name }) else {
            throw CodeLabError.projectAlreadyExists(request.name)
        }
        try await checkContainerName(request.name)
        let folder = request.folder.standardizedFileURL
        try checkInsideProjectsRoot(folder)

        let fm = FileManager.default
        if fm.fileExists(atPath: folder.path) {
            let contents = (try? fm.contentsOfDirectory(atPath: folder.path))?.filter { $0 != ".DS_Store" } ?? []
            guard contents.isEmpty else { throw CodeLabError.folderNotEmpty(folder.path) }
        }

        let project = Project(
            name: request.name,
            path: folder.path,
            documentRoot: request.layout.rawValue,
            phpVersion: request.phpVersion,
            database: request.createDatabase ? ProjectName.databaseName(for: request.name) : nil
        )
        try VirtualHostBuilder.validate(path: project.documentRootPath)

        let documentRoot = URL(fileURLWithPath: project.documentRootPath, isDirectory: true)
        try fm.createDirectory(at: documentRoot, withIntermediateDirectories: true)
        try Self.welcomePage(for: project).write(to: documentRoot.appendingPathComponent("index.php"), atomically: true, encoding: .utf8)

        try register(project)
        let report = try await apply(project, createDatabase: request.createDatabase)
        return (project, report)
    }

    /// Registra uma pasta que já existe, sem mexer nos arquivos dela.
    public func adopt(folder: URL, name: String? = nil, phpVersion: PHPVersion = .default, documentRoot: String? = nil, createDatabase: Bool = false, databaseName: String? = nil) async throws -> (Project, ApplyReport) {
        let folder = folder.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CodeLabError.folderMissing(folder.path)
        }
        try checkInsideProjectsRoot(folder)
        let projectName = name ?? ProjectName.suggestion(from: folder.lastPathComponent)
        try ProjectName.validate(projectName)
        guard !projects.contains(where: { $0.name == projectName }) else {
            throw CodeLabError.projectAlreadyExists(projectName)
        }
        try await checkContainerName(projectName)
        let project = Project(
            name: projectName,
            path: folder.path,
            documentRoot: documentRoot ?? FileBrowser.detectDocumentRoot(in: folder),
            phpVersion: phpVersion,
            database: createDatabase ? (databaseName ?? ProjectName.databaseName(for: projectName)) : nil
        )
        try VirtualHostBuilder.validate(path: project.documentRootPath)
        // Pasta vazia daria 403: ganha a página de boas-vindas (só quando não há nenhum arquivo).
        let fm = FileManager.default
        let root = URL(fileURLWithPath: project.documentRootPath, isDirectory: true)
        let contents = (try? fm.contentsOfDirectory(atPath: root.path))?.filter { $0 != ".DS_Store" }
        if contents?.isEmpty == true {
            try? Self.welcomePage(for: project).write(to: root.appendingPathComponent("index.php"), atomically: true, encoding: .utf8)
        }
        try register(project)
        let report = try await apply(project, createDatabase: createDatabase)
        return (project, report)
    }

    /// Registra um app que já tem ambiente Docker próprio (ex.: Moves): o CodeLab cuida do domínio
    /// <nome>.lab, do HTTPS e encaminha para o container. Containers, bancos e arquivos do app não mudam.
    public func adoptDockerApp(name: String, upstream: String, network: String, folder: URL?, websocket: Bool) async throws -> (Project, ApplyReport) {
        try ProjectName.validate(name)
        guard !projects.contains(where: { $0.name == name }) else { throw CodeLabError.projectAlreadyExists(name) }
        try VirtualHostBuilder.validate(upstream: upstream)
        guard network.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil else {
            throw CodeLabError.commandFailed("Nome de rede inválido: \(network)")
        }
        let project = Project(
            name: name,
            path: folder?.standardizedFileURL.path ?? NSHomeDirectory(),
            documentRoot: "",
            upstream: upstream,
            dockerNetwork: network,
            websocket: websocket
        )
        try register(project)
        let report = try await apply(project, createDatabase: false)
        return (project, report)
    }

    /// Salva mudanças (versão do PHP, pasta pública) e reaplica a configuração.
    public func update(_ project: Project) async throws -> ApplyReport {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else {
            throw CodeLabError.commandFailed("Projeto não encontrado.")
        }
        try VirtualHostBuilder.validate(path: project.documentRootPath)
        let previous = projects[index]
        projects[index] = project
        do {
            try projectsFile.save(projects)
            return try await apply(project, createDatabase: project.database != nil && previous.database == nil)
        } catch {
            projects[index] = previous
            try? projectsFile.save(projects)
            throw error
        }
    }

    /// Tira o projeto do CodeLab. Os arquivos e o banco ficam intactos.
    public func remove(_ project: Project) async throws -> ApplyReport {
        var report = ApplyReport()
        projects.removeAll { $0.id == project.id }
        try projectsFile.save(projects)
        for file in siteFiles(named: project.name) { try? FileManager.default.removeItem(at: file) }
        certificates.removeCertificate(named: project.name)
        if await docker.isApacheRunning() {
            do { try await docker.reloadApache() } catch { report.warnings.append(error.localizedDescription) }
            if !project.isDockerApp { try? await docker.removeProjectContainer(project.name) }
        }
        try writeProjectsCompose()
        return report
    }

    public func url(for project: Project) -> URL {
        project.url(secure: certificates.hasCertificate(named: project.name), httpPort: settings.httpPort, httpsPort: settings.httpsPort)
    }

    /// Gera certificado, escreve o vhost, recarrega o Apache e cria o banco.
    @discardableResult
    public func apply(_ project: Project, createDatabase: Bool) async throws -> ApplyReport {
        var report = ApplyReport()
        let file = siteFile(for: project)
        let previous = try? Data(contentsOf: file)
        report.warnings += try await writeSiteConfiguration(for: project)
        try await writeServicesConfiguration()

        try writeProjectsCompose()
        if await docker.isApacheRunning() {
            do {
                if project.isDockerApp {
                    let result = try await docker.compose(["up", "-d", "--no-deps", "httpd", "mailpit"])
                    guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
                } else {
                    try await docker.startProjectContainer(project.name, phpVersion: project.phpVersion)
                }
                try await docker.reloadApache()
            } catch {
                // Volta ao estado anterior para não deixar o Apache com configuração quebrada.
                if let previous { try? previous.write(to: file) } else { try? FileManager.default.removeItem(at: file) }
                throw error
            }
        } else {
            report.warnings.append("O ambiente está parado. O site passa a responder quando você iniciar o ambiente.")
        }

        if createDatabase, let database = project.database {
            if await docker.isRunning("db") {
                try await docker.createDatabase(database, rootPassword: settings.dbRootPassword)
            } else {
                report.warnings.append("O banco \(database) será criado quando o ambiente estiver rodando. Use \"Criar banco\" depois de iniciar.")
            }
        }
        return report
    }

    /// Certificado (se faltar ou estiver desatualizado) e o .conf do projeto. Devolve avisos.
    private func writeSiteConfiguration(for project: Project) async throws -> [String] {
        var warnings: [String] = []
        let certs = certificates
        var hasCertificate = certs.hasCertificate(named: project.name)
        // Gera de novo quando faltam nomes (ex.: um domínio extra novo).
        if !certs.hasCertificate(named: project.name, covering: project.certificateHosts) {
            if certs.isAvailable {
                do {
                    try await certs.issue(for: project)
                    hasCertificate = true
                } catch {
                    warnings.append("Não deu para gerar o HTTPS de \(project.name): \(error.localizedDescription)")
                }
            } else if !hasCertificate {
                warnings.append("mkcert não está instalado, então os projetos ficaram só com HTTP. Instale em Preparar este Mac.")
            }
        }
        let file = siteFile(for: project)
        // O arquivo muda de nome quando o projeto ganha ou perde prioridade.
        for stale in siteFiles(named: project.name) where stale != file {
            try? FileManager.default.removeItem(at: stale)
        }
        try FileManager.default.createDirectory(at: paths.sitesDirectory, withIntermediateDirectories: true)
        try VirtualHostBuilder.configuration(for: project, hasCertificate: hasCertificate, httpsPort: settings.httpsPort, lan: isShared(project))
            .write(to: file, atomically: true, encoding: .utf8)
        return warnings
    }

    /// Regenera toda a configuração (depois de iniciar o ambiente ou mudar ajustes).
    /// Escreve tudo, sobe os containers de uma vez e recarrega o Apache uma vez só.
    public func syncAll() async throws -> ApplyReport {
        var report = ApplyReport()
        for project in projects {
            let warnings = try await writeSiteConfiguration(for: project)
            report.warnings.append(contentsOf: warnings.filter { !report.warnings.contains($0) })
        }
        try await writeServicesConfiguration()
        // IP novo ou Docker Desktop mudou: confere antes de publicar, para não derrubar o Apache.
        lanBlockedReason = await checkLANPorts()
        if let reason = lanBlockedReason {
            report.warnings.append("Rede local pausada. " + reason)
        }
        try writeProjectsCompose()
        guard await docker.isApacheRunning() else {
            report.warnings.append("O ambiente está parado. Os sites passam a responder quando você iniciar o ambiente.")
            return report
        }
        for version in Set(projects.filter { !$0.isDockerApp }.map(\.phpVersion)) {
            try await docker.ensureImage(for: version)
        }
        let up = try await docker.compose(["up", "-d", "--remove-orphans"])
        guard up.succeeded else { throw CodeLabError.commandFailed(up.combinedOutput) }
        try await docker.reloadApache()
        if await docker.isRunning("db") {
            for project in projects {
                guard let database = project.database else { continue }
                try await docker.createDatabase(database, rootPassword: settings.dbRootPassword)
            }
        }
        return report
    }

    public func createDatabase(for project: Project) async throws {
        guard let database = project.database else { return }
        try await docker.createDatabase(database, rootPassword: settings.dbRootPassword)
    }

    /// O Apache usa o primeiro vhost que casa com o nome, na ordem dos arquivos.
    /// Projetos com domínios extras ficam em 00-<nome>.conf para vencer curingas como *.connect.lab.
    public func siteFile(for project: Project) -> URL {
        paths.sitesDirectory.appendingPathComponent(project.hasPriority ? "00-\(project.name).conf" : "\(project.name).conf")
    }

    private func siteFiles(named name: String) -> [URL] {
        ["\(name).conf", "00-\(name).conf"].map { paths.sitesDirectory.appendingPathComponent($0) }
    }

    /// Troca os domínios extras de um projeto e reaplica a configuração.
    public func setExtraDomains(_ domains: [String], for project: Project) async throws -> ApplyReport {
        let cleaned = Array(Set(domains.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })).sorted()
        for host in cleaned {
            try ExtraDomain.validate(host)
            if let owner = projects.first(where: { $0.id != project.id && ($0.domain == host || $0.aliases.contains(host) || $0.subdomainHosts.contains(host)) }) {
                throw CodeLabError.invalidProjectName("\(host) já é do projeto \(owner.name).")
            }
        }
        var updated = project
        updated.extraDomains = cleaned.isEmpty ? nil : cleaned
        return try await update(updated)
    }

    /// Troca os servidores SSH do projeto. Só grava o registro: não mexe no Apache nem nos containers.
    @discardableResult
    public func setServers(_ servers: [RemoteServer], for project: Project) throws -> Project {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else {
            throw CodeLabError.commandFailed("Projeto não encontrado.")
        }
        var cleaned: [RemoteServer] = []
        for raw in servers {
            var server = raw
            server.name = raw.name.trimmingCharacters(in: .whitespaces)
            server.host = raw.host.trimmingCharacters(in: .whitespaces)
            server.user = raw.user.trimmingCharacters(in: .whitespaces)
            let key = raw.keyPath?.trimmingCharacters(in: .whitespaces) ?? ""
            server.keyPath = server.authentication == .key && !key.isEmpty ? key : nil
            let folder = raw.remotePath?.trimmingCharacters(in: .whitespaces) ?? ""
            server.remotePath = folder.isEmpty ? nil : folder
            try server.validate()
            guard !cleaned.contains(where: { $0.name.lowercased() == server.name.lowercased() }) else {
                throw CodeLabError.invalidProjectName("Já existe um servidor chamado \(server.name) neste projeto.")
            }
            cleaned.append(server)
        }
        let previous = projects[index]
        projects[index].servers = cleaned.isEmpty ? nil : cleaned
        do {
            try projectsFile.save(projects)
        } catch {
            projects[index] = previous
            throw error
        }
        return projects[index]
    }

    /// Troca os logins de teste do projeto. Não mexe no Apache: só no projects.json e na lista da rede.
    @discardableResult
    public func setTestLogins(_ logins: [TestLogin], for project: Project) throws -> Project {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else {
            throw CodeLabError.commandFailed("Projeto não encontrado.")
        }
        let cleaned = logins.map { $0.cleaned() }
        for login in cleaned { try login.validate() }
        let previous = projects[index]
        projects[index].testLogins = cleaned.isEmpty ? nil : cleaned
        do {
            try projectsFile.save(projects)
        } catch {
            projects[index] = previous
            throw error
        }
        return projects[index]
    }

    /// Troca os subdomínios de um projeto (api.<nome>.lab → pasta, redirecionamento ou proxy) e reaplica.
    /// Pastas podem vir relativas à pasta do projeto; precisam estar dentro da pasta raiz, que é o que o Docker enxerga.
    /// Uma pasta que ainda não existe é criada, com uma página simples para não dar 403.
    public func setSubdomains(_ subdomains: [Subdomain], for project: Project) async throws -> ApplyReport {
        var cleaned: [Subdomain] = []
        var foldersToCreate: [URL] = []
        for raw in subdomains {
            var subdomain = raw
            subdomain.name = raw.name.trimmingCharacters(in: .whitespaces).lowercased()
            subdomain.target = raw.target.trimmingCharacters(in: .whitespaces)
            try Subdomain.validate(name: subdomain.name)
            guard !cleaned.contains(where: { $0.name == subdomain.name }) else {
                throw CodeLabError.invalidProjectName("\(project.host(for: subdomain)) aparece duas vezes.")
            }
            let host = project.host(for: subdomain)
            if let owner = projects.first(where: { $0.id != project.id && ($0.extraDomains ?? []).contains(host) }) {
                throw CodeLabError.invalidProjectName("\(host) já é um domínio extra do projeto \(owner.name).")
            }
            switch subdomain.kind {
            case .folder:
                guard !project.isDockerApp else {
                    throw CodeLabError.commandFailed("\(project.name) tem ambiente Docker próprio, sem PHP do CodeLab. Para \(host), use Encaminhar para um container.")
                }
                guard !subdomain.target.isEmpty else { throw CodeLabError.commandFailed("Escolha a pasta de \(host).") }
                subdomain.target = project.resolveFolder(subdomain.target)
                try VirtualHostBuilder.validate(path: subdomain.target)
                let folder = URL(fileURLWithPath: subdomain.target, isDirectory: true)
                try checkInsideProjectsRoot(folder)
                if !FileManager.default.fileExists(atPath: folder.path) { foldersToCreate.append(folder) }
            case .redirect:
                try Subdomain.validate(redirect: subdomain.target)
            case .proxy:
                try VirtualHostBuilder.validate(upstream: subdomain.target)
            }
            cleaned.append(subdomain)
        }
        for folder in foldersToCreate {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let host = cleaned.first { $0.target == folder.path }.map(project.host(for:)) ?? project.domain
            try? Self.subdomainPlaceholder(host: host, folder: folder.path)
                .write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        }
        var updated = project
        updated.subdomains = cleaned.isEmpty ? nil : cleaned.sorted { $0.name < $1.name }
        return try await update(updated)
    }

    static func subdomainPlaceholder(host: String, folder: String) -> String {
        let escape = { (text: String) in
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        return """
        <!doctype html>
        <html lang="pt-BR">
        <head><meta charset="utf-8"><title>\(host)</title>
        <style>body{font:16px -apple-system,system-ui,sans-serif;display:grid;place-items:center;min-height:100vh;margin:0;background:#f5f5f7;color:#1d1d1f}p{color:#6e6e73}</style>
        </head>
        <body><main style="text-align:center"><h1>\(host)</h1><p>\(escape(folder))</p><p>Página criada pelo CodeLab. Pode apagar.</p></main></body>
        </html>

        """
    }

    // MARK: - Interno

    private func register(_ project: Project) throws {
        projects.append(project)
        projects.sort { $0.name < $1.name }
        try projectsFile.save(projects)
    }

    /// HTTPS de phpmyadmin.lab e mail.lab. Sem certificado eles continuam acessíveis por HTTP.
    private func writeServicesConfiguration() async throws {
        let file = paths.sitesDirectory.appendingPathComponent("_services.conf")
        let certs = certificates
        if !certs.hasCertificate(named: "_services", covering: CertificateManager.serviceHosts) && certs.isAvailable {
            try? await certs.issueServicesCertificate()
        }
        if certs.hasCertificate(named: "_services") {
            try VirtualHostBuilder.servicesConfiguration().write(to: file, atomically: true, encoding: .utf8)
            try VirtualHostBuilder.lanDefaultConfiguration()
                .write(to: paths.sitesDirectory.appendingPathComponent("000-lan.conf"), atomically: true, encoding: .utf8)
        }
    }

    func checkInsideProjectsRoot(_ folder: URL) throws {
        let root = URL(fileURLWithPath: settings.projectsRoot).standardizedFileURL.resolvingSymlinksInPath().path
        let target = folder.standardizedFileURL.resolvingSymlinksInPath().path
        guard target == root || target.hasPrefix(root.hasSuffix("/") ? root : root + "/") else {
            throw CodeLabError.outsideProjectsRoot(folder: folder.path, root: settings.projectsRoot)
        }
    }

    static func welcomePage(for project: Project) -> String {
        """
        <?php
        // Página inicial criada pelo CodeLab. Pode apagar quando começar o projeto.
        $database = \(project.database.map { "'\($0)'" } ?? "null");
        $dbStatus = 'sem banco';
        if ($database) {
            try {
                new PDO("mysql:host=db;dbname=$database;charset=utf8mb4", 'root', getenv('CODELAB_DB_ROOT_PASSWORD') ?: 'root');
                $dbStatus = "conectado a $database";
            } catch (Throwable $e) {
                $dbStatus = 'erro: ' . $e->getMessage();
            }
        }
        ?>
        <!doctype html>
        <html lang="pt-BR">
        <head>
            <meta charset="utf-8">
            <title>\(project.name)</title>
            <style>
                body { font: 16px -apple-system, system-ui, sans-serif; display: grid; place-items: center; min-height: 100vh; margin: 0; background: #f5f5f7; color: #1d1d1f; }
                main { text-align: center; }
                h1 { font-weight: 600; margin-bottom: .25em; }
                p { color: #6e6e73; margin: .25em 0; }
            </style>
        </head>
        <body>
            <main>
                <h1>\(project.name)</h1>
                <p>PHP <?= PHP_VERSION ?> · Banco: <?= htmlspecialchars($dbStatus) ?></p>
                <p><?= htmlspecialchars(__DIR__) ?></p>
            </main>
        </body>
        </html>

        """
    }
}
