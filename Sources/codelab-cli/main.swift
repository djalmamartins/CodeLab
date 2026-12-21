import CodeLabCore
import Foundation

// Linha de comando do CodeLab: as mesmas operações do app, úteis no Terminal e em scripts.
// Uso: swift run codelab-cli <comando>

let usage = """
Uso: codelab-cli <comando>

  setup [pasta-raiz]                 Instala o ambiente e define a pasta que o Docker enxerga
  up | down | status                 Liga, desliga ou mostra os serviços
  create <nome> [--in <pasta>] [--php 8.1|8.2|8.3|8.4] [--root] [--no-db]
                                     Cria a pasta, o domínio <nome>.lab, o HTTPS e o banco
  adopt <pasta> [--name <nome>] [--php <versão>] [--docroot <subpasta>] [--db [<banco>]]
                                     Registra uma pasta que já existe
  adopt-docker <nome> --upstream http://container:80 --network <rede> [--path <pasta>] [--websocket]
                                     Registra um app com ambiente Docker próprio (só domínio, HTTPS e proxy)
  domain <nome> add|remove <dominio> Domínio extra, ex.: domain talk add talk.connect.lab
  sub <nome> [list]                  Lista os subdomínios do projeto
  sub <nome> add <sub> --pasta <pasta> | --redirect <url> | --proxy <url>
                                     api.<nome>.lab serve uma pasta (relativa ao projeto ou absoluta),
                                     redireciona para um endereço ou encaminha para um container
  sub <nome> remove <sub>            Tira o subdomínio (ele volta a abrir o site principal)
  www <nome> on|off                  <nome>.lab redireciona para www.<nome>.lab
  list                               Lista os projetos
  remove <nome>                      Tira o projeto do CodeLab (não apaga arquivos nem banco)
  shell <nome>                       Abre um shell dentro do container do projeto
  ssh <nome> [servidor]              Entra por SSH num servidor cadastrado no app (o primeiro, se não disser qual)
  envs                               Lista todos os ambientes Docker do Mac
  sync                               Regenera a configuração de todos os projetos
  dns                                Configura /etc/resolver/lab (pede senha de administrador)
  pair-code                          Gera um código de pareamento para o CodeLab Connect (vale 10 min;
                                     funciona com a tela bloqueada, desde que o app esteja aberto)
  version                            Mostra a versão e se há uma mais nova publicada no GitHub

Variável CODELAB_HOME troca a pasta de dados (padrão: ~/Library/Application Support/CodeLab).
"""

func option(_ name: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}

func printReport(_ report: ApplyReport) {
    for warning in report.warnings { print("aviso: \(warning)") }
}

let paths: CodeLabPaths = ProcessInfo.processInfo.environment["CODELAB_HOME"]
    .map { CodeLabPaths(supportDirectory: URL(fileURLWithPath: $0, isDirectory: true)) } ?? .standard
/// Dentro do app instalado o ambiente fica em Contents/Resources/environment; no repositório, em environment/.
let template: URL = {
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let bundled = executable.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/environment", isDirectory: true)
    if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("compose.yaml").path) {
        return bundled
    }
    return URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("environment", isDirectory: true)
}()

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else {
    print(usage)
    exit(0)
}

do {
    let service = try ProjectService(paths: paths)
    switch command {
    case "setup":
        var settings = service.settings
        if args.count > 1 { settings.projectsRoot = URL(fileURLWithPath: args[1]).standardizedFileURL.path }
        try service.updateSettings(settings)
        try service.installEnvironment(from: template)
        print("Ambiente instalado em \(paths.environmentDirectory.path)")
        print("Pasta visível para o Docker: \(settings.projectsRoot)")

    case "up":
        print("Subindo o ambiente (a primeira vez constrói as imagens e demora alguns minutos)…")
        try service.installEnvironment(from: template)
        printReport(try await service.startEnvironment())
        print("Ambiente rodando.")

    case "down":
        try await service.docker.stop()
        print("Ambiente parado.")

    case "status":
        for item in try await service.docker.status() {
            print("\(item.service.padding(toLength: 12, withPad: " ", startingAt: 0)) \(item.status)")
        }

    case "create":
        guard args.count > 1 else { print(usage); exit(1) }
        let parent = option("--in", in: args).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: service.settings.effectiveParentFolder, isDirectory: true)
        let request = NewProjectRequest(
            name: args[1],
            parentFolder: parent,
            layout: args.contains("--root") ? .projectRoot : .publicFolder,
            phpVersion: option("--php", in: args).flatMap(PHPVersion.init(rawValue:)) ?? .default,
            createDatabase: !args.contains("--no-db")
        )
        let (project, report) = try await service.create(request)
        printReport(report)
        print("Criado: \(project.path)")
        print("Endereço: \(service.url(for: project))")

    case "adopt":
        guard args.count > 1 else { print(usage); exit(1) }
        let (project, report) = try await service.adopt(
            folder: URL(fileURLWithPath: args[1], isDirectory: true),
            name: option("--name", in: args),
            phpVersion: option("--php", in: args).flatMap(PHPVersion.init(rawValue:)) ?? .default,
            documentRoot: option("--docroot", in: args),
            createDatabase: args.contains("--db"),
            databaseName: option("--db", in: args).flatMap { $0.hasPrefix("--") ? nil : $0 }
        )
        printReport(report)
        print("Adotado: \(project.name) → \(project.documentRootPath)")

    case "adopt-docker":
        guard args.count > 1, let upstream = option("--upstream", in: args), let network = option("--network", in: args) else {
            print(usage); exit(1)
        }
        let (project, report) = try await service.adoptDockerApp(
            name: args[1],
            upstream: upstream,
            network: network,
            folder: option("--path", in: args).map { URL(fileURLWithPath: $0, isDirectory: true) },
            websocket: args.contains("--websocket")
        )
        printReport(report)
        print("Adotado: \(service.url(for: project)) → \(upstream)")

    case "domain":
        guard args.count > 3, ["add", "remove"].contains(args[2]),
              let project = service.projects.first(where: { $0.name == args[1] }) else {
            print(usage); exit(1)
        }
        var domains = project.extraDomains ?? []
        if args[2] == "add" { domains.append(args[3].lowercased()) } else { domains.removeAll { $0 == args[3].lowercased() } }
        printReport(try await service.setExtraDomains(domains, for: project))
        let current = service.projects.first(where: { $0.id == project.id })?.extraDomains ?? []
        print("Domínios extras de \(project.name): \(current.isEmpty ? "nenhum" : current.joined(separator: ", "))")

    case "sub":
        guard args.count > 1, let project = service.projects.first(where: { $0.name == args[1] }) else {
            print(usage); exit(1)
        }
        var subdomains = project.subdomains ?? []
        let action = args.count > 2 ? args[2] : "list"
        switch action {
        case "list":
            break
        case "add":
            let kinds: [(String, Subdomain.Kind)] = [("--pasta", .folder), ("--folder", .folder), ("--redirect", .redirect), ("--proxy", .proxy)]
            guard args.count > 3, let match = kinds.first(where: { args.contains($0.0) }),
                  let target = option(match.0, in: args) else {
                print(usage); exit(1)
            }
            let name = args[3].lowercased()
            subdomains.removeAll { $0.name == name }
            subdomains.append(Subdomain(name: name, kind: match.1, target: target))
            printReport(try await service.setSubdomains(subdomains, for: project))
        case "remove":
            guard args.count > 3 else { print(usage); exit(1) }
            subdomains.removeAll { $0.name == args[3].lowercased() }
            printReport(try await service.setSubdomains(subdomains, for: project))
        default:
            print(usage); exit(1)
        }
        let current = service.projects.first(where: { $0.id == project.id }) ?? project
        if (current.subdomains ?? []).isEmpty { print("\(current.name) não tem subdomínios próprios.") }
        for subdomain in current.subdomains ?? [] {
            print("\(current.host(for: subdomain).padding(toLength: 32, withPad: " ", startingAt: 0)) \(subdomain.kind.label.lowercased())  \(subdomain.target)")
        }
        for item in SubdomainDiscovery.taken(for: current, in: service.projects) {
            print("\(item.host.padding(toLength: 32, withPad: " ", startingAt: 0)) projeto \(item.owner)")
        }
        let registered = SubdomainDiscovery.registered(for: current, in: service.projects, hosts: await service.registeredHosts())
        if !registered.isEmpty {
            print("\nJá registrados no Mac (hoje respondem pelo curinga *.\(current.domain)):")
            for item in registered {
                print("  \(item.host.padding(toLength: 30, withPad: " ", startingAt: 0)) \(RegisteredHosts.summary(item.sources))")
            }
        }
        let found = SubdomainDiscovery.suggestions(for: current, in: service.projects)
        if !found.isEmpty {
            print("\nEncontrados na pasta (ative com: codelab-cli sub \(current.name) add <sub> --pasta <pasta>):")
            for suggestion in found {
                print("  \("\(suggestion.name).\(current.domain)".padding(toLength: 30, withPad: " ", startingAt: 0)) \(suggestion.folder)  (\(suggestion.reason))")
            }
        }

    case "www":
        guard args.count > 2, ["on", "off"].contains(args[2]),
              var project = service.projects.first(where: { $0.name == args[1] }) else {
            print(usage); exit(1)
        }
        project.preferWWW = args[2] == "on" ? true : nil
        printReport(try await service.update(project))
        print(args[2] == "on" ? "\(project.domain) agora vai para www.\(project.domain)" : "\(project.domain) responde direto")

    case "list":
        for project in service.projects {
            let runtime = project.upstream.map { "→ \($0)" } ?? project.phpVersion.label
            let extra = (project.extraDomains ?? []).map { " +\($0)" }.joined()
            print("\(project.domain.padding(toLength: 28, withPad: " ", startingAt: 0)) \(runtime)  \(project.path)\(extra)")
        }

    case "remove":
        guard args.count > 1, let project = service.projects.first(where: { $0.name == args[1] }) else {
            print("Projeto não encontrado.")
            exit(1)
        }
        printReport(try await service.remove(project))
        print("Removido do CodeLab. Os arquivos continuam em \(project.path)")

    case "shell":
        guard args.count > 1, let project = service.projects.first(where: { $0.name == args[1] }),
              let docker = service.docker.dockerPath else {
            print("Projeto não encontrado.")
            exit(1)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: docker)
        process.arguments = ProjectShell.dockerArguments(for: project)
        try process.run()
        process.waitUntilExit()
        exit(process.terminationStatus)

    case "ssh":
        guard args.count > 1, let project = service.projects.first(where: { $0.name == args[1] }) else {
            print("Projeto não encontrado.")
            exit(1)
        }
        let servers = project.servers ?? []
        let wanted = args.count > 2 ? args[2].lowercased() : nil
        guard let server = wanted.map({ name in servers.first { $0.name.lowercased() == name } }) ?? servers.first else {
            print(servers.isEmpty
                  ? "\(project.name) não tem servidor cadastrado. Cadastre em CodeLab > \(project.name) > Servidores."
                  : "Servidores de \(project.name): \(servers.map(\.name).joined(separator: ", "))")
            exit(1)
        }
        let script = try RemoteShell.writeCommandFile(for: server, project: project)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [script.path]
        try process.run()
        process.waitUntilExit()
        exit(process.terminationStatus)

    case "envs":
        for env in try await service.docker.allComposeProjects() {
            print("\(env.name.padding(toLength: 24, withPad: " ", startingAt: 0)) \(env.runningCount)/\(env.containers.count) rodando  \(env.workingDirectory ?? "")")
        }

    case "sync":
        printReport(try await service.syncAll())
        print("Configuração regenerada.")

    case "version", "--version":
        print("CodeLab \(CodeLabVersion.current)")
        let current = AppVersion(CodeLabVersion.current)!
        if let release = try await UpdateChecker().availableUpdate(current: current) {
            print("Versão nova disponível: \(release.version) (\(release.pageURL.absoluteString))")
            print("Abra o CodeLab e clique em Atualizar, ou baixe: \(release.dmgURL.absoluteString)")
        } else {
            print("Está atualizado.")
        }

    case "pair-code":
        guard service.settings.isLANSharingEnabled else {
            throw CodeLabError.commandFailed("O compartilhamento na rede está desligado. Ligue em CodeLab › Ajustes › Rede local.")
        }
        let pairing = LANPairing(file: paths.supportDirectory.appendingPathComponent("lan-devices.json"))
        let code = pairing.newCode()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let digits = Array(code.code)
        print("Código: \(String(digits[0..<3])) \(String(digits[3...]))")
        print("Vale até \(formatter.string(from: code.expiresAt)), para um computador só.")
        let addresses = LANAddress.allPrivateIPv4()
        if !addresses.isEmpty {
            print("Endereços deste Mac: \(addresses.map { LANAddress.isTailscale($0) ? "\($0) (Tailscale)" : $0 }.joined(separator: ", "))")
        }
        print("O CodeLab precisa estar aberto neste Mac para o pareamento funcionar.")

    case "dns":
        try await service.system.configureResolver(port: service.settings.dnsPort)
        print("Pronto: *.lab agora resolve para 127.0.0.1")

    default:
        print(usage)
        exit(1)
    }
} catch {
    FileHandle.standardError.write(Data("erro: \(error.localizedDescription)\n".utf8))
    exit(1)
}
