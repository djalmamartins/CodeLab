import AppKit
import CodeLabCore
import SwiftUI

enum SidebarItem: Hashable {
    case environment
    case project(UUID)
}

/// Estado do app. Toda operação passa por `perform`, que mostra progresso, erros e avisos.
@MainActor
@Observable
final class AppModel {
    let service: ProjectService

    var projects: [Project] = []
    var settings: CodeLabSettings
    var selection: SidebarItem? = .environment

    var dockerRunning = false
    var services: [ServiceStatus] = []
    /// Todos os ambientes docker compose do Mac (CodeLab e outros, como o lab antigo).
    var composeProjects: [ComposeProject] = []
    /// Nomes como erp.connect.lab que já aparecem no Mac (hosts, configs antigas, .env, containers).
    var registeredHosts = RegisteredHosts()
    /// Ícone do site de cada projeto (favicon), para a lista e o cabeçalho. Sem ícone, fica o globo.
    var favicons: [UUID: NSImage] = [:]
    @ObservationIgnored private var faviconsLoadedAt: [UUID: Date] = [:]
    var mkcertInstalled = false
    var certificateAuthorityTrusted = false
    var dnsConfigured = false
    /// Ferramentas do Mac (Homebrew, Docker, mkcert, Git).
    var prerequisites = PrerequisiteReport(installed: Set(Prerequisite.allCases), dockerInstalledButStopped: false)
    var showingPrepareMac = false
    /// A versão nova do app trouxe outra configuração do Docker; aplica quando o ambiente sobe de novo.
    var environmentUpdatePending = false

    var activity: String?
    var errorMessage: String?
    var warnings: [String] = []

    var showingNewProject = false
    var adoptRequest: FolderRequest?

    // Rede local (CodeLab Connect)
    let lanPairing: LANPairing
    private var lanServer: LANShareServer?
    /// Escuta nos IPs da rede (47880/47843) e repassa para o Apache em 127.0.0.1.
    private let lanForwarder = LANForwarder()
    var lanForwardProblem: String?
    var lanDevices: [PairedDevice] = []
    var lanCode: PairingCode?
    /// Erro do servidor de pareamento (ex.: porta em uso). nil = tudo certo.
    var lanServerProblem: String?
    /// O Docker recusou publicar no IP da rede (ex.: opção do Docker Desktop desligada).
    var lanBlocked: String?
    /// Acesso de fora da rede (auxiliar codelab-remote, dentro do app).
    private let remoteAccess = RemoteAccess()
    var remoteStatus = RemoteAccessStatus.off
    var lanAddress: String? { service.lanAddress }
    var lanAddresses: [String] { service.lanAddresses }

    init() {
        var initialError: String?
        var loaded = try? ProjectService()
        if loaded == nil {
            // Registro corrompido: abre vazio numa pasta temporária e avisa, sem apagar nada.
            initialError = "Não foi possível ler os projetos salvos em \(CodeLabPaths.standard.projectsFile.path)."
            let fallback = CodeLabPaths(supportDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("CodeLab-\(UUID().uuidString)"))
            loaded = try? ProjectService(paths: fallback)
        }
        guard let service = loaded else { fatalError("CodeLab não conseguiu iniciar.") }
        self.service = service
        settings = service.settings
        projects = service.projects
        errorMessage = initialError
        lanPairing = LANPairing(file: service.paths.supportDirectory.appendingPathComponent("lan-devices.json"))
        lanDevices = lanPairing.devices
    }

    /// Ambiente Docker que vai dentro do app (Contents/Resources/environment) ou, no `swift run`, a pasta do repositório.
    static var environmentTemplate: URL {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("environment", isDirectory: true),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("compose.yaml").path) {
            return bundled
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("environment", isDirectory: true)
    }

    var isEnvironmentRunning: Bool {
        services.first { $0.service == "httpd" }?.isRunning ?? false
    }

    func project(id: UUID) -> Project? { projects.first { $0.id == id } }

    func hasCertificate(_ project: Project) -> Bool {
        service.certificates.hasCertificate(named: project.name)
    }

    func url(for project: Project) -> URL {
        service.url(for: project)
    }

    // MARK: - Ciclo de vida

    func bootstrap() async {
        do {
            environmentUpdatePending = try service.installEnvironment(from: Self.environmentTemplate)
        } catch {
            errorMessage = "Não foi possível preparar o ambiente: \(error.localizedDescription)"
        }
        await refresh()
        // Com o ambiente parado, a configuração nova entra sozinha no próximo Iniciar.
        if !isEnvironmentRunning { environmentUpdatePending = false }
        // Primeira abertura (ou Mac novo): mostra o que falta instalar.
        if !prerequisites.isComplete { showingPrepareMac = true }
        await restartEnvironmentIfUpdated()
        remoteAccess.onChange = { [weak self] status in
            Task { @MainActor in self?.remoteStatus = status }
        }
        updateLANServer()
        lanForwarder.onProblem = { [weak self] problem in
            Task { @MainActor in self?.lanForwardProblem = problem }
        }
        // Mantém o status (janela e barra de menus) atualizado mesmo quando o ambiente muda por fora.
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            if activity == nil { await refresh(full: false) }
            // Mudou de rede (outro Wi-Fi, IP novo do roteador): publica o Apache no IP novo.
            if activity == nil, settings.isLANSharingEnabled, service.refreshLANAddress() {
                await perform("Rede mudou: atualizando o compartilhamento…") { try await service.syncAll() }
            }
            updateLANForwarder()
        }
    }

    // MARK: - Rede local

    /// Nome que aparece nos outros computadores.
    static var lanServerName: String {
        "CodeLab em \(Host.current().localizedName ?? "Mac")"
    }

    func setLANSharing(_ enabled: Bool) async {
        await perform(enabled ? "Compartilhando na rede…" : "Parando o compartilhamento…") {
            try await service.setLANSharing(enabled)
        }
        settings = service.settings
        updateLANServer()
    }

    func setShared(_ shared: Bool, for project: Project) async {
        var updated = project
        updated.sharedOnLAN = shared ? true : nil
        await update(updated)
    }

    func setRemoteAccess(_ enabled: Bool) {
        applyRemoteSettings(enabled: enabled, controlURL: settings.remoteControlURL)
    }

    /// Troca o servidor de coordenação. Devolve false se o endereço não vale.
    func setRemoteControlURL(_ raw: String) -> Bool {
        let parsed = RemoteAccess.normalizedControlURL(raw)
        guard parsed.valid else { return false }
        applyRemoteSettings(enabled: settings.remoteAccess == true, controlURL: parsed.value)
        return true
    }

    private func applyRemoteSettings(enabled: Bool, controlURL: String?) {
        do {
            try service.setRemoteAccess(enabled, controlURL: controlURL)
        } catch {
            errorMessage = error.localizedDescription
        }
        settings = service.settings
        updateRemoteAccess()
    }

    func logoutRemoteAccess() { remoteAccess.logout() }

    /// Liga ou desliga o auxiliar conforme os Ajustes. Só funciona com o CodeLab aberto, como a rede local.
    private func updateRemoteAccess() {
        guard settings.isRemoteAccessEnabled else {
            remoteAccess.update(nil)
            return
        }
        remoteAccess.update(.init(
            helper: Self.remoteHelper, directory: service.remoteDirectory,
            name: Host.current().localizedName ?? "mac", controlURL: settings.remoteControlURL,
            forwards: service.remoteForwards
        ))
    }

    /// Contents/MacOS/codelab-remote (scripts/build-app.sh).
    private static var remoteHelper: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/codelab-remote")
    }

    func newPairingCode() {
        lanCode = lanPairing.newCode()
    }

    func cancelPairingCode() {
        lanPairing.cancelCode()
        lanCode = nil
    }

    func removeDevice(_ device: PairedDevice) {
        lanPairing.remove(device.id)
        lanDevices = lanPairing.devices
    }

    /// Chamado pela tela enquanto ela está aberta: o código some quando alguém pareia ou ele vence.
    func refreshLAN() {
        lanDevices = lanPairing.devices
        lanCode = lanPairing.currentCode()
        lanBlocked = service.lanBlockedReason
    }

    /// Abre ou fecha a escuta nos IPs da rede conforme o compartilhamento, os IPs e o Apache.
    func updateLANForwarder() {
        if settings.isLANSharingEnabled, let binding = service.lanBinding {
            lanForwarder.update(LANForwarder.routes(for: binding))
        } else {
            lanForwarder.stop()
            lanForwardProblem = nil
        }
    }

    /// Liga o servidor de pareamento (Bonjour + porta 47801) quando o compartilhamento está ligado.
    func updateLANServer() {
        updateLANForwarder()
        updateRemoteAccess()
        guard settings.isLANSharingEnabled else {
            lanServer?.stop()
            lanServer = nil
            lanServerProblem = nil
            cancelPairingCode()
            return
        }
        guard lanServer == nil else { return }
        let handler = LANShareHandler(serverName: Self.lanServerName, pairing: lanPairing) { [weak self] in
            guard let self else {
                return LANShareManifest(server: "", address: nil, httpPort: 80, httpsPort: 443, hosts: [], projects: [], certificateAuthority: nil)
            }
            return await self.lanManifest()
        }
        let server = LANShareServer(port: settings.effectiveLANSharePort, handler: handler)
        server.onStateChange = { [weak self] problem in
            Task { @MainActor in self?.lanServerProblem = problem }
        }
        do {
            try server.start()
            lanServer = server
        } catch {
            lanServerProblem = "Não deu para abrir a porta \(settings.effectiveLANSharePort): \(error.localizedDescription)"
        }
    }

    private func lanManifest() async -> LANShareManifest {
        await service.lanManifest(serverName: Self.lanServerName, registered: registeredHosts, remote: remoteStatus)
    }

    /// `full: false` é a atualização periódica: só o estado do Docker, sem consultar Keychain e mkcert.
    func refresh(full: Bool = true) async {
        dockerRunning = await service.docker.isDockerRunning()
        services = dockerRunning ? ((try? await service.docker.status()) ?? []) : []
        composeProjects = dockerRunning ? ((try? await service.docker.allComposeProjects()) ?? []) : []
        projects = service.projects
        guard full else { return }
        registeredHosts = await service.registeredHosts()
        prerequisites = await Prerequisites().check()
        mkcertInstalled = service.certificates.isAvailable
        dnsConfigured = service.system.isResolverConfigured(port: settings.dnsPort)
        if mkcertInstalled, let caRoot = try? await service.certificates.caRoot() {
            certificateAuthorityTrusted = await service.system.isCertificateAuthorityTrusted(caRoot: caRoot)
        } else {
            certificateAuthorityTrusted = false
        }
        projects = service.projects
    }

    /// Roda uma operação mostrando o que está acontecendo, e depois atualiza tudo.
    func perform(_ label: String, _ operation: () async throws -> ApplyReport?) async {
        activity = label
        errorMessage = nil
        defer { activity = nil }
        do {
            if let report = try await operation() { warnings = report.warnings }
        } catch {
            errorMessage = error.localizedDescription
        }
        projects = service.projects
        await refresh()
    }

    // MARK: - Preparar o Mac

    /// mkcert e Git instalam em segundo plano; Homebrew e Docker abrem no Terminal porque pedem senha.
    func installMissingTools() async {
        let missing = prerequisites.missing
        // Sem Homebrew ou sem Docker, tudo vai para o Terminal num script só.
        let needsTerminal = missing.contains { !$0.installsInBackground }
        if needsTerminal {
            do {
                let script = try Prerequisites.writeTerminalScript(for: missing)
                open(script, withBundleID: "com.apple.Terminal", appName: "Terminal")
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }
        for item in missing {
            await perform("Instalando \(item.title)…") {
                try await Prerequisites().installInBackground(item)
                return nil
            }
            if errorMessage != nil { return }
        }
    }

    func install(_ item: Prerequisite) async {
        if item.installsInBackground && prerequisites.installed.contains(.homebrew) {
            await perform("Instalando \(item.title)…") {
                try await Prerequisites().installInBackground(item)
                return nil
            }
        } else {
            // Sem Homebrew, o script instala ele primeiro.
            let items = item == .homebrew || prerequisites.installed.contains(.homebrew) ? [item] : [.homebrew, item]
            do {
                let script = try Prerequisites.writeTerminalScript(for: items)
                open(script, withBundleID: "com.apple.Terminal", appName: "Terminal")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func openDocker() {
        let app = Prerequisites.dockerApps.first { FileManager.default.fileExists(atPath: $0) }
        guard let app else { return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app), configuration: .init()) { _, _ in }
    }

    // MARK: - Ambiente

    func startEnvironment() async {
        await perform("Iniciando o ambiente… (na primeira vez as imagens são construídas e isso leva alguns minutos)") {
            try service.installEnvironment(from: Self.environmentTemplate)
            return try await service.startEnvironment()
        }
        if errorMessage == nil { environmentUpdatePending = false }
    }

    /// `up -d` recria só os containers cuja configuração mudou; os outros seguem no ar.
    func applyEnvironmentUpdate() async {
        await perform("Aplicando a configuração nova do ambiente…") {
            try await service.startEnvironment()
        }
        if errorMessage == nil { environmentUpdatePending = false }
    }

    /// Primeira abertura de uma versão nova: recria todo o ambiente (Apache, PHP, banco, serviços) com a
    /// configuração dela. Assim nada fica rodando com portas ou opções da versão anterior.
    func restartEnvironmentIfUpdated() async {
        let key = "lastRunVersion"
        let current = CodeLabVersion.current
        guard UserDefaults.standard.string(forKey: key) != current else { return }
        if isEnvironmentRunning {
            await perform("CodeLab \(current) instalado: reiniciando o ambiente com a configuração nova…") {
                try service.installEnvironment(from: Self.environmentTemplate)
                return try await service.restartAfterUpdate()
            }
            guard errorMessage == nil else { return } // tenta de novo na próxima abertura
            environmentUpdatePending = false
        }
        UserDefaults.standard.set(current, forKey: key)
    }

    func stopEnvironment() async {
        await perform("Parando o ambiente…") {
            try await service.docker.stop()
            return nil
        }
    }

    func restartEnvironment() async {
        // Recria (não só reinicia): assim cada container pega a configuração atual, inclusive portas.
        await perform("Reiniciando o ambiente…") {
            try service.installEnvironment(from: Self.environmentTemplate)
            return try await service.restartAfterUpdate()
        }
    }

    func configureDNS() async {
        await perform("Configurando os domínios .lab…") {
            try await service.system.configureResolver(port: settings.dnsPort)
            return nil
        }
    }

    /// Cria a autoridade certificadora local (como usuário) e pede a senha para confiar nela.
    func trustCertificates() async {
        await perform("Configurando o HTTPS local…") {
            let caRoot = try await service.certificates.caRoot()
            if !FileManager.default.fileExists(atPath: caRoot.appendingPathComponent("rootCA.pem").path) {
                try await service.certificates.issueServicesCertificate()
            }
            try await service.system.trustCertificateAuthority(caRoot: caRoot)
            return try await service.syncAll()
        }
    }

    /// Liga ou desliga outro ambiente do Docker (start/stop: nada é apagado).
    func setComposeProject(_ name: String, running: Bool) async {
        await perform(running ? "Ligando \(name)…" : "Parando \(name)…") {
            try await service.docker.setComposeProject(name, running: running)
            return nil
        }
    }

    /// Container do projeto (tem o mesmo nome do projeto).
    func container(for project: Project) -> ContainerInfo? {
        composeProjects.first { $0.name == "codelab" }?.containers.first { $0.name == project.name }
    }

    // MARK: - Projetos

    func createProject(_ request: NewProjectRequest) async -> Bool {
        var created: Project?
        await perform("Criando \(request.name)…") {
            let (project, report) = try await service.create(request)
            created = project
            return report
        }
        if let created { selection = .project(created.id) }
        return created != nil
    }

    func beginAdopt() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: settings.projectsRoot)
        panel.prompt = "Adotar"
        panel.message = "Escolha a pasta de um projeto que já existe."
        if panel.runModal() == .OK, let url = panel.url { adoptRequest = FolderRequest(folder: url) }
    }

    func adopt(folder: URL, name: String, phpVersion: PHPVersion, documentRoot: String, createDatabase: Bool) async -> Bool {
        var adopted: Project?
        await perform("Adotando \(name)…") {
            let (project, report) = try await service.adopt(folder: folder, name: name, phpVersion: phpVersion, documentRoot: documentRoot, createDatabase: createDatabase)
            adopted = project
            return report
        }
        if let adopted { selection = .project(adopted.id) }
        return adopted != nil
    }

    func update(_ project: Project) async {
        await perform("Aplicando mudanças em \(project.name)…") {
            try await service.update(project)
        }
    }

    func setExtraDomains(_ domains: [String], for project: Project) async {
        await perform("Aplicando domínios de \(project.name)…") {
            try await service.setExtraDomains(domains, for: project)
        }
    }

    /// Devolve true quando deu certo, para a folha poder fechar.
    func setSubdomains(_ subdomains: [Subdomain], for project: Project) async -> Bool {
        await perform("Aplicando subdomínios de \(project.name)…") {
            try await service.setSubdomains(subdomains, for: project)
        }
        return errorMessage == nil
    }

    /// Salva os servidores SSH. Senhas novas vão para o Keychain; as de servidores tirados da lista são apagadas.
    /// Devolve true quando deu certo, para a folha poder fechar.
    func setServers(_ servers: [RemoteServer], passwords: [UUID: String], for project: Project) -> Bool {
        errorMessage = nil
        do {
            for server in servers where server.authentication == .password {
                if let password = passwords[server.id], !password.isEmpty {
                    try ServerKeychain.setPassword(password, for: server)
                } else if !ServerKeychain.hasPassword(for: server) {
                    throw CodeLabError.invalidProjectName("Digite a senha de \(server.name).")
                }
            }
            try service.setServers(servers, for: project)
            let kept = Set(servers.filter { $0.authentication == .password }.map(\.id))
            for old in project.servers ?? [] where !kept.contains(old.id) { ServerKeychain.removePassword(for: old) }
            projects = service.projects
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Salva os logins de teste. Devolve true quando deu certo, para a folha poder fechar.
    func setTestLogins(_ logins: [TestLogin], for project: Project) -> Bool {
        errorMessage = nil
        do {
            try service.setTestLogins(logins, for: project)
            projects = service.projects
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Abre o Terminal já conectado por SSH ao servidor, na pasta do projeto lá.
    func openServerShell(_ server: RemoteServer, for project: Project) {
        do {
            let file = try RemoteShell.writeCommandFile(for: server, project: project)
            open(file, withBundleID: "com.apple.Terminal", appName: "Terminal")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ project: Project) async {
        await perform("Removendo \(project.name) do CodeLab…") {
            let report = try await service.remove(project)
            for server in project.servers ?? [] { ServerKeychain.removePassword(for: server) }
            selection = .environment
            return report
        }
    }

    func createDatabase(for project: Project) async {
        var updated = project
        if updated.database == nil { updated.database = ProjectName.databaseName(for: project.name) }
        await perform("Criando o banco…") {
            if updated != project { return try await service.update(updated) }
            try await service.createDatabase(for: updated)
            return nil
        }
    }

    func saveSettings(_ newValue: CodeLabSettings) {
        // O compartilhamento é ligado na hora pela própria chave; o rascunho dos Ajustes não mexe nele.
        var newValue = newValue
        newValue.lanSharing = settings.lanSharing
        newValue.lanSharePort = settings.lanSharePort
        newValue.remoteAccess = settings.remoteAccess
        newValue.remoteControlURL = settings.remoteControlURL
        do {
            try service.updateSettings(newValue)
            settings = newValue
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Abrir coisas no Mac

    /// Busca os ícones que faltam (ou que têm mais de 10 minutos). Roda em segundo plano, sem travar a tela.
    func refreshFavicons(force: Bool = false) {
        for project in projects {
            if !force, let at = faviconsLoadedAt[project.id], Date().timeIntervalSince(at) < 600 { continue }
            faviconsLoadedAt[project.id] = Date()
            let site = url(for: project)
            Task {
                let data = await Favicon.load(for: project, site: site)
                if let data, let image = NSImage(data: data) {
                    favicons[project.id] = image
                } else {
                    favicons[project.id] = nil
                }
            }
        }
    }

    func openInBrowser(_ project: Project) {
        NSWorkspace.shared.open(url(for: project))
    }

    func openURL(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }

    func openInFinder(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openInEditor(_ url: URL) {
        open(url, withBundleID: settings.editorBundleID, appName: Editor.name(for: settings.editorBundleID))
    }

    /// Abre o Terminal já dentro do container do projeto (composer, php artisan…).
    func openProjectShell(_ project: Project) {
        guard let docker = service.docker.dockerPath else {
            errorMessage = CodeLabError.toolMissing("Docker").localizedDescription
            return
        }
        guard container(for: project)?.isRunning == true else {
            errorMessage = "O container \(project.name) não está rodando. Inicie o ambiente primeiro."
            return
        }
        do {
            let file = try ProjectShell.writeCommandFile(for: project, dockerPath: docker)
            open(file, withBundleID: "com.apple.Terminal", appName: "Terminal")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Abre o Claude Code ou o Codex no Terminal, na pasta do projeto, com o nível de permissão dos Ajustes.
    /// Se ainda não estiver instalado, abre o Terminal com o comando de instalação.
    func openAssistant(_ assistant: AIAssistant, for project: Project) {
        do {
            let file: URL
            if let path = assistant.installedPath {
                file = try assistant.writeCommandFile(
                    for: project,
                    executablePath: path,
                    level: settings.aiPermissionLevel,
                    dockerPath: service.docker.dockerPath ?? "docker"
                )
            } else {
                file = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-instalar-\(assistant.rawValue).command")
                let script = """
                #!/bin/zsh -l
                echo 'Instalando \(assistant.title)…'
                \(assistant.installCommand)
                echo
                echo 'Pronto. Volte ao CodeLab e clique de novo no botão.'

                """
                try script.write(to: file, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            }
            open(file, withBundleID: "com.apple.Terminal", appName: "Terminal")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openInTerminal(_ url: URL) {
        open(url, withBundleID: "com.apple.Terminal", appName: "Terminal")
    }

    private func open(_ url: URL, withBundleID bundleID: String, appName: String) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            errorMessage = "\(appName) não está instalado. Escolha outro editor nos Ajustes."
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

enum Editor {
    static let known: [(bundleID: String, name: String)] = [
        ("com.microsoft.VSCode", "Visual Studio Code"),
        ("com.todesktop.230313mzl4w4u92", "Cursor"),
        ("dev.zed.Zed", "Zed"),
        ("com.jetbrains.PhpStorm", "PhpStorm"),
        ("com.panic.Nova", "Nova"),
        ("com.sublimetext.4", "Sublime Text"),
        ("com.apple.TextEdit", "TextEdit"),
    ]

    static var installed: [(bundleID: String, name: String)] {
        known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    static func name(for bundleID: String) -> String {
        known.first { $0.bundleID == bundleID }?.name ?? bundleID
    }
}
