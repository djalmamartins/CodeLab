@testable import CodeLabCore
import Foundation
import XCTest

final class LANShareTests: XCTestCase {
    func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("codelab-lan-\(UUID().uuidString)/lan-devices.json")
    }

    // MARK: Endereço

    func testPrivateAddresses() {
        XCTAssertTrue(LANAddress.isPrivate("192.168.0.10"))
        XCTAssertTrue(LANAddress.isPrivate("10.1.2.3"))
        XCTAssertTrue(LANAddress.isPrivate("172.20.0.1"))
        XCTAssertFalse(LANAddress.isPrivate("172.32.0.1"))
        XCTAssertFalse(LANAddress.isPrivate("8.8.8.8"))
        XCTAssertFalse(LANAddress.isPrivate("127.0.0.1"))
        XCTAssertFalse(LANAddress.isPrivate("192.168.0"))
    }

    func testPicksWiFiOverDockerAndVPN() {
        let list = [
            (name: "bridge100", address: "192.168.64.1"),
            (name: "utun3", address: "10.8.0.2"),
            (name: "en1", address: "192.168.0.20"),
            (name: "en0", address: "192.168.0.15"),
            (name: "lo0", address: "127.0.0.1"),
        ]
        XCTAssertEqual(LANAddress.best(from: list), "192.168.0.15")
        XCTAssertEqual(LANAddress.best(from: [(name: "eth0", address: "10.0.0.5"), (name: "docker0", address: "172.17.0.1")]), "10.0.0.5")
        XCTAssertNil(LANAddress.best(from: [(name: "utun0", address: "10.8.0.2")]))
        // Tailscale (utun com 100.64/10) entra, mas depois da rede local.
        XCTAssertTrue(LANAddress.isTailscale("100.101.5.7"))
        XCTAssertFalse(LANAddress.isTailscale("100.128.0.1"))
        XCTAssertFalse(LANAddress.isTailscale("100.63.0.1"))
        XCTAssertEqual(LANAddress.ordered(from: [(name: "utun4", address: "100.101.5.7"), (name: "en0", address: "10.0.0.10"),
                                                 (name: "utun5", address: "10.8.0.2")]),
                       ["10.0.0.10", "100.101.5.7"])
        XCTAssertEqual(LANAddress.best(from: [(name: "utun4", address: "100.101.5.7")]), "100.101.5.7")
    }

    // MARK: Apache e Docker

    func testOnlySharedProjectsListenOnLANPorts() throws {
        var project = Project(name: "cartilha", path: "/Users/dj/Sites/cartilha", documentRoot: "public")
        project.subdomains = [Subdomain(name: "status", kind: .folder, target: "/Users/dj/Sites/cartilha/status")]
        let local = try VirtualHostBuilder.configuration(for: project, hasCertificate: true)
        XCTAssertFalse(local.contains("8080"))
        XCTAssertFalse(local.contains("8443"))

        let shared = try VirtualHostBuilder.configuration(for: project, hasCertificate: true, lan: true)
        XCTAssertTrue(shared.contains("<VirtualHost *:80 *:8080>"))
        XCTAssertEqual(shared.components(separatedBy: "<VirtualHost *:443 *:8443>").count - 1, 2, "site e subdomínio")
        XCTAssertFalse(shared.contains("<VirtualHost *:443>"))

        let httpOnly = try VirtualHostBuilder.configuration(for: project, hasCertificate: false, lan: true)
        XCTAssertEqual(httpOnly.components(separatedBy: "<VirtualHost *:80 *:8080>").count - 1, 2)
    }

    func testServicesNeverListenOnLAN() {
        XCTAssertFalse(VirtualHostBuilder.servicesConfiguration().contains("8443"))
        XCTAssertTrue(VirtualHostBuilder.lanDefaultConfiguration().contains("Require all denied"))
    }

    func testComposePublishesOnlyOnLANAddress() {
        let project = Project(name: "cbc", path: "/Users/dj/Sites/cbc", documentRoot: "")
        let off = ProjectContainers.composeFile(for: [project])
        XCTAssertFalse(off.contains("8080"))

        let lan = ProjectContainers.LANBinding(address: "192.168.0.15", httpPort: 80, httpsPort: 443)
        let on = ProjectContainers.composeFile(for: [project], lan: lan)
        // Docker só em 127.0.0.1: quem escuta no IP da rede é o próprio CodeLab (LANForwarder).
        XCTAssertTrue(on.contains("  httpd:\n    ports:\n      - \"127.0.0.1:47980:8080\"\n      - \"127.0.0.1:47943:8443\""))
        XCTAssertFalse(on.contains("192.168.0.15"))
        XCTAssertFalse(on.contains("0.0.0.0"))

        // Cabo e Wi-Fi: publica nos dois IPs.
        let two = ProjectContainers.composeFile(for: [project], lan: .init(addresses: ["10.0.0.10", "10.0.0.34"], httpPort: 47880, httpsPort: 47843))
        XCTAssertFalse(two.contains("10.0.0."), "nenhum IP da rede no Docker")
        let twoIPs = ProjectContainers.LANBinding(addresses: ["10.0.0.10", "10.0.0.34"], httpPort: 47880, httpsPort: 47843)
        XCTAssertEqual(twoIPs.endpoints.map(\.httpPort), [47880, 47880])
        XCTAssertEqual(twoIPs.endpoints.map(\.address), ["10.0.0.10", "10.0.0.34"])
        XCTAssertEqual(LANAddress.ordered(from: [("en1", "10.0.0.34"), ("en0", "10.0.0.10"), ("bridge100", "192.168.64.1"), ("utun3", "10.8.0.2")]),
                       ["10.0.0.10", "10.0.0.34"])

        // Sem projetos, só a entrada da rede.
        XCTAssertTrue(ProjectContainers.composeFile(for: [], lan: lan).contains("127.0.0.1:47980:8080"))

        // Com rede Docker própria, um único bloco httpd com portas e redes.
        var docker = Project(name: "moves", path: "/x", documentRoot: "", upstream: "http://moves-app-1:80", dockerNetwork: "moves_default")
        docker.sharedOnLAN = true
        let both = ProjectContainers.composeFile(for: [docker], lan: lan)
        XCTAssertEqual(both.components(separatedBy: "  httpd:").count - 1, 1)
        XCTAssertTrue(both.contains("    ports:"))
        XCTAssertTrue(both.contains("    networks:"))
    }

    // MARK: Lista

    func testManifestListsOnlySharedProjects() {
        var cartilha = Project(name: "cartilha", path: "/p/cartilha", documentRoot: "public")
        cartilha.sharedOnLAN = true
        cartilha.subdomains = [Subdomain(name: "status", kind: .folder, target: "/p/cartilha/status")]
        var cbc = Project(name: "cbc", path: "/p/cbc", documentRoot: "", extraDomains: ["cbc.org.lab"])
        cbc.sharedOnLAN = true
        cbc.preferWWW = true
        let connect = Project(name: "connect", path: "/p/connect", documentRoot: "")

        var settings = CodeLabSettings()
        settings.httpPort = 80
        settings.httpsPort = 443
        let manifest = LANShareManifest.make(
            server: "Mac mini", address: "192.168.0.15", settings: settings,
            projects: [connect, cbc, cartilha], registered: RegisteredHosts(),
            hasCertificate: { $0.name == "cartilha" }, certificateAuthority: "PEM"
        )
        XCTAssertEqual(manifest.hosts, ["cartilha.lab", "www.cartilha.lab", "status.cartilha.lab", "cbc.lab", "www.cbc.lab", "cbc.org.lab"])
        XCTAssertFalse(manifest.hosts.contains { $0.contains("connect") })
        XCTAssertEqual(manifest.projects.map(\.url), ["https://cartilha.lab", "http://www.cbc.lab"])
        XCTAssertEqual(manifest.certificateAuthority, "PEM")
        XCTAssertEqual(manifest.projects[0].subdomains, ["https://status.cartilha.lab"])
        XCTAssertEqual(manifest.projects[1].subdomains, ["http://cbc.org.lab"])

        // Subdomínio que só aparece nos acessos do Apache (o curinga atende) também entra na lista.
        var registered = RegisteredHosts()
        registered.scan(text: "10.0.0.234 - - [20/Dec/2026] \"GET /novidade HTTP/1.1\" 200 512 \"-\" \"Edge\" host=novidade.cartilha.lab", source: "acessos no Apache")
        let more = LANShareManifest.make(server: "Mac mini", address: nil, settings: settings, projects: [connect, cbc, cartilha],
                                         registered: registered, hasCertificate: { _ in true }, certificateAuthority: nil)
        XCTAssertTrue(more.hosts.contains("novidade.cartilha.lab"))
        XCTAssertEqual(more.projects[0].subdomains, ["https://novidade.cartilha.lab", "https://status.cartilha.lab"])
    }

    func testManifestCarriesTestLogins() throws {
        var cartilha = Project(name: "cartilha", path: "/p/cartilha", documentRoot: "public")
        cartilha.sharedOnLAN = true
        cartilha.testLogins = [
            TestLogin(label: "Administrador", user: "admin@cartilha", password: "123456"),
            TestLogin(label: "Professor", host: " https://Professor.cartilha.lab/ ", user: "prof", password: "abc", note: "  ").cleaned(),
        ]
        let manifest = LANShareManifest.make(server: "Mac", address: nil, settings: CodeLabSettings(), projects: [cartilha],
                                             registered: RegisteredHosts(), hasCertificate: { _ in true }, certificateAuthority: nil)
        let logins = try XCTUnwrap(manifest.projects.first?.logins)
        XCTAssertEqual(logins.map(\.label), ["Administrador", "Professor"])
        XCTAssertTrue(logins[0].url.hasSuffix("://cartilha.lab") || logins[0].url.contains("cartilha.lab"))
        XCTAssertTrue(logins[1].url.contains("professor.cartilha.lab"))
        XCTAssertNil(logins[1].note)
        // O endereço só do curinga entra no hosts do Windows para abrir.
        XCTAssertTrue(manifest.hosts.contains("professor.cartilha.lab"))

        XCTAssertThrowsError(try TestLogin(label: "Vazio", user: "", password: "").validate())
        // Projeto não liberado não manda logins.
        cartilha.sharedOnLAN = nil
        let none = LANShareManifest.make(server: "Mac", address: nil, settings: CodeLabSettings(), projects: [cartilha],
                                         registered: RegisteredHosts(), hasCertificate: { _ in true }, certificateAuthority: nil)
        XCTAssertTrue(none.projects.isEmpty)
    }

    func testFindsSubdomainsInAccessLogsAndCode() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-reg-\(UUID().uuidString)")
        let logs = root.appendingPathComponent("logs"), code = root.appendingPathComponent("cartilha")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: code.appendingPathComponent("vendor"), withIntermediateDirectories: true)
        try "x host=status.cartilha.lab\n".write(to: logs.appendingPathComponent("cartilha-access.log"), atomically: true, encoding: .utf8)
        try "<a href=\"https://painel.cartilha.lab\">".write(to: code.appendingPathComponent("index.php"), atomically: true, encoding: .utf8)
        try "lib.cartilha.lab".write(to: code.appendingPathComponent("vendor/x.php"), atomically: true, encoding: .utf8)
        var registered = RegisteredHosts()
        registered.scanAccessLogs(in: logs)
        registered.scanProjectCode([Project(name: "cartilha", path: code.path, documentRoot: "")])
        XCTAssertEqual(registered.hosts, ["painel.cartilha.lab", "status.cartilha.lab"])
    }

    // MARK: Pareamento

    func testPairingWithCode() throws {
        let pairing = LANPairing(file: tempFile())
        let now = Date()
        XCTAssertEqual(pairing.pair(code: "123456", deviceName: "PC", address: nil, now: now), .noCode)

        let code = pairing.newCode(now: now)
        XCTAssertEqual(code.code.count, 6)
        guard case .paired(let device) = pairing.pair(code: code.code, deviceName: "Notebook da Ana\n", address: "192.168.0.30", now: now) else {
            return XCTFail("deveria parear")
        }
        XCTAssertEqual(device.name, "Notebook da Ana")
        XCTAssertEqual(device.token.count, 64)
        // O código vale para um computador só.
        XCTAssertEqual(pairing.pair(code: code.code, deviceName: "Outro", address: nil, now: now), .noCode)
        XCTAssertNotNil(pairing.device(forToken: device.token, address: nil))
        XCTAssertNil(pairing.device(forToken: "x", address: nil))
        XCTAssertNil(pairing.device(forToken: "", address: nil))

        // Fica salvo.
        let reloaded = LANPairing(file: pairing.devicesFileURLForTests)
        XCTAssertEqual(reloaded.devices.map(\.name), ["Notebook da Ana"])
        reloaded.remove(device.id)
        XCTAssertNil(reloaded.device(forToken: device.token, address: nil))
    }

    /// O codelab-cli gera o código num processo e o app confere em outro (tela bloqueada).
    func testCodeFromAnotherProcess() {
        let file = tempFile()
        let app = LANPairing(file: file)
        let cli = LANPairing(file: file)
        let now = Date()
        let code = cli.newCode(now: now)
        XCTAssertEqual(app.currentCode(now: now)?.code, code.code)
        let wrong = code.code == "000000" ? "111111" : "000000"
        XCTAssertEqual(app.pair(code: wrong, deviceName: "PC", address: nil, now: now), .wrongCode)
        XCTAssertEqual(cli.currentCode(now: now)?.failedAttempts, 1)
        guard case .paired = app.pair(code: code.code, deviceName: "PC", address: nil, now: now) else {
            return XCTFail("deveria parear com o código do cli")
        }
        XCTAssertNil(cli.currentCode(now: now))
        cli.newCode(now: now)
        app.cancelCode()
        XCTAssertNil(cli.currentCode(now: now))
    }

    func testCodeExpiresAndLocksAfterWrongAttempts() {
        let pairing = LANPairing(file: tempFile())
        let now = Date()
        let code = pairing.newCode(now: now)
        XCTAssertEqual(pairing.pair(code: code.code, deviceName: "PC", address: nil, now: now.addingTimeInterval(601)), .noCode)

        let second = pairing.newCode(now: now)
        let wrong = second.code == "000000" ? "111111" : "000000"
        for _ in 0..<PairingCode.maxAttempts - 1 {
            XCTAssertEqual(pairing.pair(code: wrong, deviceName: "PC", address: nil, now: now), .wrongCode)
        }
        XCTAssertNotNil(pairing.currentCode(now: now))
        XCTAssertEqual(pairing.pair(code: wrong, deviceName: "PC", address: nil, now: now), .wrongCode)
        XCTAssertNil(pairing.currentCode(now: now), "5 erros invalidam o código")
        XCTAssertEqual(pairing.pair(code: second.code, deviceName: "PC", address: nil, now: now), .noCode)
    }

    // MARK: HTTP

    func testParseRequest() {
        let raw = Data("POST /v1/pair HTTP/1.1\r\nHost: 192.168.0.15:47801\r\nContent-Type: application/json\r\nContent-Length: 12\r\n\r\n{\"code\":\"1\"}".utf8)
        XCTAssertEqual(HTTPRequest.parse(raw.dropLast(3)), .incomplete)
        XCTAssertEqual(HTTPRequest.parse(Data("GET / HTTP/1.1\r\nHost: x".utf8)), .incomplete)
        XCTAssertEqual(HTTPRequest.parse(Data("lixo\r\n\r\n".utf8)), .invalid)
        guard case .complete(let request) = HTTPRequest.parse(raw + Data(" ".utf8)) else { return XCTFail() }
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/v1/pair")
        XCTAssertEqual(request.headers["content-type"], "application/json")
        XCTAssertEqual(String(data: request.body, encoding: .utf8), "{\"code\":\"1\"}")
    }

    func testHandlerFlow() async throws {
        let pairing = LANPairing(file: tempFile())
        let manifest = LANShareManifest(server: "Mac", address: "192.168.0.15", httpPort: 80, httpsPort: 443,
                                        hosts: ["cartilha.lab"], projects: [], certificateAuthority: nil)
        let handler = LANShareHandler(serverName: "Mac", pairing: pairing, manifest: { manifest })

        let hello = await handler.respond(to: HTTPRequest(method: "GET", path: "/v1/hello"), from: nil)
        XCTAssertEqual(hello.status, 200)
        XCTAssertTrue(String(decoding: hello.body, as: UTF8.self).contains("\"app\":\"CodeLab\""))

        let denied = await handler.respond(to: HTTPRequest(method: "GET", path: "/v1/manifest"), from: nil)
        XCTAssertEqual(denied.status, 401)

        let code = pairing.newCode()
        let wrong = await handler.respond(to: HTTPRequest(method: "POST", path: "/v1/pair",
                                                          body: Data("{\"code\":\"x\",\"device\":\"PC\"}".utf8)), from: nil)
        XCTAssertEqual(wrong.status, 403)
        let paired = await handler.respond(to: HTTPRequest(method: "POST", path: "/v1/pair",
                                                           body: Data("{\"code\":\"\(code.code)\",\"device\":\"PC\"}".utf8)), from: nil)
        XCTAssertEqual(paired.status, 200)
        struct Reply: Decodable { let token: String; let manifest: LANShareManifest }
        let reply = try JSONDecoder().decode(Reply.self, from: paired.body)
        XCTAssertEqual(reply.manifest.hosts, ["cartilha.lab"])

        let ok = await handler.respond(to: HTTPRequest(method: "GET", path: "/v1/manifest",
                                                       headers: ["authorization": "Bearer \(reply.token)"]), from: nil)
        XCTAssertEqual(ok.status, 200)
        XCTAssertEqual(try JSONDecoder().decode(LANShareManifest.self, from: ok.body), manifest)

        let serialized = String(decoding: ok.serialized, as: UTF8.self)
        XCTAssertTrue(serialized.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(serialized.contains("Content-Length: \(ok.body.count)\r\n"))
    }
}

extension LANPairing {
    var devicesFileURLForTests: URL { fileURL }
}

/// Docker falso que recusa portas privilegiadas no IP da rede, como o Docker Desktop sem a opção ligada.
final class PrivilegedPortRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var recorded: [[String]] { lock.withLock { calls } }

    func run(_ executable: String, _ arguments: [String], cwd: URL?, input: Data?) async throws -> CommandResult {
        lock.withLock { calls.append(arguments) }
        switch arguments.first {
        case "inspect": return CommandResult(exitCode: 0, stdout: "sha256:abc\n", stderr: "")
        case "run":
            return CommandResult(exitCode: 125, stdout: "", stderr: "docker: Error response from daemon: ports are not available: exposing port TCP 192.168.0.15:47880 -> 127.0.0.1:0: listen tcp4 192.168.0.15:47880: bind: address already in use")
        default: return CommandResult(exitCode: 1, stdout: "", stderr: "")
        }
    }
}

final class LANSharingSafetyTests: XCTestCase {
    func testRefusesToShareWhenDockerCannotBindAndKeepsApacheAlone() async throws {
        // Um "docker" no PATH para o serviço achar; quem responde é o runner falso.
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-fakebin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let fake = bin.appendingPathComponent("docker")
        try "#!/bin/sh\nexit 1\n".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let oldPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        setenv("PATH", bin.path + ":" + oldPath, 1)
        defer { setenv("PATH", oldPath, 1) }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-lan-\(UUID().uuidString)")
        let runner = PrivilegedPortRunner()
        let service = try ProjectService(paths: CodeLabPaths(supportDirectory: root), runner: runner)
        service.lanAddressProvider = { ["192.168.0.15", "192.168.0.16"] }
        var settings = service.settings
        settings.httpPort = 80
        settings.httpsPort = 443
        try service.updateSettings(settings)

        do {
            _ = try await service.setLANSharing(true)
            XCTFail("deveria recusar")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("As portas 47980/47943 deste Mac já estão em uso"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("Nada mudou"))
        }
        XCTAssertFalse(service.settings.isLANSharingEnabled)
        XCTAssertNil(service.lanBinding)
        XCTAssertFalse(runner.recorded.contains { $0.first == "compose" }, "não pode mexer no ambiente")
        let run = try XCTUnwrap(runner.recorded.first { $0.first == "run" })
        XCTAssertTrue(run.contains("127.0.0.1:47943:443"))
        XCTAssertTrue(run.contains("127.0.0.1:47980:80"))
        XCTAssertTrue(run.contains("--rm"))
    }

    func testPortProblemMessages() {
        XCTAssertTrue(ProjectService.lanPortProblem("port is already allocated", address: "10.0.0.10", ports: "47880/47843").contains("já estão em uso"))
        XCTAssertTrue(ProjectService.lanPortProblem("boom", address: "10.0.0.10", ports: "47880/47843").contains("10.0.0.10"))
    }
}

final class MessagePartsTests: XCTestCase {
    func testHumanMessageWithAdvice() {
        let parts = MessageParts("O Docker Desktop não deixa usar as portas 80/443 no IP da rede (10.0.0.10). Ligue em Docker Desktop › Settings.\n\nNada mudou: o compartilhamento continua desligado.")
        XCTAssertEqual(parts.title, "O Docker Desktop não deixa usar as portas 80/443 no IP da rede (10.0.0.10).")
        XCTAssertEqual(parts.summary, "Ligue em Docker Desktop › Settings.\nNada mudou: o compartilhamento continua desligado.")
        XCTAssertNil(parts.details)
    }

    func testDockerOutputGoesToDetails() {
        let output = """
         Container codelab-db-1 Running
         Container mvs Recreate
         Container mvs Error response from daemon: Conflict. The container name "/e064f0d7642f_mvs" is already in use.
        Error response from daemon: Conflict. The container name "/e064f0d7642f_mvs" is already in use.
        """
        let parts = MessageParts(output)
        XCTAssertEqual(parts.title, "O comando falhou")
        XCTAssertTrue(parts.summary?.hasPrefix("Error response from daemon: Conflict.") == true)
        XCTAssertTrue(parts.details?.contains("codelab-db-1") == true)

        let mixed = MessageParts("Não foi possível criar o banco loja_db.\n" + output)
        XCTAssertEqual(mixed.title, "Não foi possível criar o banco loja_db.")
        XCTAssertNil(mixed.summary)
        XCTAssertNotNil(mixed.details)

        let inline = MessageParts("O Docker não conseguiu abrir as portas: docker: Error response from daemon: ports are not available")
        XCTAssertEqual(inline.title, "O Docker não conseguiu abrir as portas.")
        XCTAssertTrue(inline.details?.contains("ports are not available") == true)
    }
}
