@testable import CodeLabCore
import Foundation
import XCTest

final class ProjectNameTests: XCTestCase {
    func testValidNames() throws {
        for name in ["loja", "loja-da-ana", "a1", "x"] { XCTAssertNoThrow(try ProjectName.validate(name), name) }
    }

    func testInvalidNames() {
        for name in ["", "Loja", "-loja", "loja-", "loja_da_ana", "loja.lab", "www", "phpmyadmin", String(repeating: "a", count: 41)] {
            XCTAssertThrowsError(try ProjectName.validate(name), name)
        }
    }

    func testSuggestion() {
        XCTAssertEqual(ProjectName.suggestion(from: "Loja da Ana"), "loja-da-ana")
        XCTAssertEqual(ProjectName.suggestion(from: "Ação_Única 2!"), "acao-unica-2")
        XCTAssertEqual(ProjectName.suggestion(from: "--x--"), "x")
    }

    func testDatabaseName() {
        XCTAssertEqual(ProjectName.databaseName(for: "loja-da-ana"), "loja_da_ana_db")
    }
}

final class VirtualHostTests: XCTestCase {
    let project = Project(name: "loja", path: "/Users/dj/Sites/loja", documentRoot: "public", phpVersion: .php81)

    func testHTTPOnly() throws {
        let conf = try VirtualHostBuilder.configuration(for: project, hasCertificate: false)
        XCTAssertTrue(conf.contains("ServerName loja.lab"))
        XCTAssertTrue(conf.contains("ServerAlias www.loja.lab *.loja.lab"))
        XCTAssertTrue(conf.contains("DocumentRoot \"/Users/dj/Sites/loja/public\""))
        XCTAssertTrue(conf.contains("proxy:fcgi://loja:9000"))
        XCTAssertTrue(conf.contains("<FilesMatch \"\\.php$\">"))
        XCTAssertFalse(conf.contains("443"))
    }

    func testHTTPSRedirects() throws {
        let conf = try VirtualHostBuilder.configuration(for: project, hasCertificate: true)
        XCTAssertTrue(conf.contains("<VirtualHost *:443>"))
        XCTAssertTrue(conf.contains("RewriteRule ^ https://%1%{REQUEST_URI} [R=302,L]"))
        let withPort = try VirtualHostBuilder.configuration(for: project, hasCertificate: true, httpsPort: 8743)
        XCTAssertTrue(withPort.contains("RewriteRule ^ https://%1:8743%{REQUEST_URI} [R=302,L]"))
        XCTAssertEqual(project.url(secure: true, httpsPort: 8743).absoluteString, "https://loja.lab:8743")
        XCTAssertEqual(project.url(secure: false).absoluteString, "http://loja.lab")
        XCTAssertTrue(conf.contains("/usr/local/apache2/conf/certs/loja.pem"))
    }

    func testRejectsQuotesInPath() {
        var bad = project
        bad.path = "/Users/dj/\"evil"
        XCTAssertThrowsError(try VirtualHostBuilder.configuration(for: bad, hasCertificate: false))
    }
}

final class DockerStatusTests: XCTestCase {
    func testParsesLinePerObject() {
        let output = """
        {"Service":"db","State":"running","Status":"Up 2 minutes"}
        {"Service":"httpd","State":"exited","Status":"Exited (1)"}
        """
        let status = DockerEnvironment.parseStatus(output)
        XCTAssertEqual(status.map(\.service), ["httpd", "db"])
        XCTAssertFalse(status[0].isRunning)
        XCTAssertTrue(status[1].isRunning)
    }

    func testParsesArray() {
        let status = DockerEnvironment.parseStatus(#"[{"Service":"dns","State":"running","Status":"Up"}]"#)
        XCTAssertEqual(status.first?.service, "dns")
    }
}

final class ProcessRunnerTests: XCTestCase {
    /// A v1 travava quando um comando escrevia mais que o buffer do pipe.
    func testLargeOutputDoesNotHang() async throws {
        let result = try await ProcessRunner().run("/bin/sh", ["-c", "yes a | head -c 2000000; echo erro >&2"])
        XCTAssertEqual(result.stdout.count, 2_000_000)
        XCTAssertEqual(result.stderr, "erro\n")
    }

    func testInput() async throws {
        let result = try await ProcessRunner().run("/bin/cat", [], cwd: nil, input: Data("olá".utf8))
        XCTAssertEqual(result.stdout, "olá")
    }
}

/// Runner falso: docker parado, mkcert inexistente.
struct OfflineRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String], cwd: URL?, input: Data?) async throws -> CommandResult {
        CommandResult(exitCode: 1, stdout: "", stderr: "offline")
    }
}

final class ProjectServiceTests: XCTestCase {
    var root: URL!
    var service: ProjectService!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = CodeLabPaths(supportDirectory: root.appendingPathComponent("support"))
        service = try ProjectService(paths: paths, runner: OfflineRunner())
        var settings = service.settings
        settings.projectsRoot = root.appendingPathComponent("projects").path
        try service.updateSettings(settings)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCreateScaffoldsAndRegisters() async throws {
        let parent = root.appendingPathComponent("projects/clientes")
        let (project, report) = try await service.create(NewProjectRequest(name: "loja", parentFolder: parent))
        XCTAssertEqual(project.path, parent.appendingPathComponent("loja").path)
        XCTAssertEqual(project.database, "loja_db")
        XCTAssertTrue(FileManager.default.fileExists(atPath: project.documentRootPath + "/index.php"))
        let conf = try String(contentsOf: service.siteFile(for: project), encoding: .utf8)
        XCTAssertTrue(conf.contains("ServerName loja.lab"))
        XCTAssertFalse(report.warnings.isEmpty, "Ambiente parado deve gerar aviso")

        let reloaded = try ProjectService(paths: service.paths, runner: OfflineRunner())
        XCTAssertEqual(reloaded.projects.map(\.name), ["loja"])
    }

    func testRejectsFolderOutsideRoot() async {
        do {
            _ = try await service.create(NewProjectRequest(name: "fora", parentFolder: URL(fileURLWithPath: "/tmp/fora-\(UUID())")))
            XCTFail("deveria falhar")
        } catch let error as CodeLabError {
            guard case .outsideProjectsRoot = error else { return XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }
    }

    func testRejectsDuplicatesAndNonEmptyFolders() async throws {
        let parent = root.appendingPathComponent("projects")
        _ = try await service.create(NewProjectRequest(name: "loja", parentFolder: parent))
        do {
            _ = try await service.create(NewProjectRequest(name: "loja", parentFolder: parent))
            XCTFail("duplicado")
        } catch {}
        let existing = parent.appendingPathComponent("blog")
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
        try "x".write(to: existing.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        do {
            _ = try await service.create(NewProjectRequest(name: "blog", parentFolder: parent))
            XCTFail("pasta não vazia")
        } catch {}
    }

    func testAdoptDetectsPublicFolderAndKeepsFiles() async throws {
        let folder = root.appendingPathComponent("projects/Meu Site")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("public"), withIntermediateDirectories: true)
        try "<?php".write(to: folder.appendingPathComponent("public/index.php"), atomically: true, encoding: .utf8)
        let (project, _) = try await service.adopt(folder: folder)
        XCTAssertEqual(project.name, "meu-site")
        XCTAssertEqual(project.documentRoot, "public")

        _ = try await service.remove(project)
        XCTAssertTrue(service.projects.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("public/index.php").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: service.siteFile(for: project).path))
    }

    func testSubdomainFolderRedirectAndProxy() async throws {
        let (project, _) = try await service.create(NewProjectRequest(name: "loja", parentFolder: root.appendingPathComponent("projects")))
        _ = try await service.setSubdomains([
            Subdomain(name: "API", kind: .folder, target: "api/public"),
            Subdomain(name: "docs", kind: .redirect, target: "https://exemplo.com/docs"),
            Subdomain(name: "app", kind: .proxy, target: "http://host.docker.internal:5173"),
        ], for: project)
        let saved = try XCTUnwrap(service.projects.first)
        XCTAssertEqual(saved.subdomains?.map(\.name), ["api", "app", "docs"])
        let apiFolder = project.path + "/api/public"
        XCTAssertEqual(saved.subdomains?.first?.target, apiFolder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: apiFolder + "/index.html"), "pasta nova ganha página")

        let conf = try String(contentsOf: service.siteFile(for: saved), encoding: .utf8)
        XCTAssertTrue(conf.contains("ServerName api.loja.lab\n    DocumentRoot \"\(apiFolder)\""))
        XCTAssertTrue(conf.contains("SetHandler \"proxy:fcgi://loja:9000\""))
        XCTAssertTrue(conf.contains("Redirect 302 / \"https://exemplo.com/docs/\""))
        XCTAssertTrue(conf.contains("ProxyPass / http://host.docker.internal:5173/"))
        XCTAssertTrue(conf.contains("loja-api-error.log"))
        // Os subdomínios vêm antes do site principal, que tem o curinga *.loja.lab.
        let main = try XCTUnwrap(conf.range(of: "ServerName loja.lab"))
        XCTAssertLessThan(try XCTUnwrap(conf.range(of: "ServerName api.loja.lab")).lowerBound, main.lowerBound)

        _ = try await service.setSubdomains([], for: saved)
        XCTAssertNil(service.projects.first?.subdomains)
        XCTAssertFalse(try String(contentsOf: service.siteFile(for: saved), encoding: .utf8).contains("api.loja.lab"))
    }

    func testDiscoversExistingSubdomains() async throws {
        let (project, _) = try await service.create(NewProjectRequest(name: "loja", parentFolder: root.appendingPathComponent("projects")))
        let fm = FileManager.default
        let base = URL(fileURLWithPath: project.path)
        try fm.createDirectory(at: base.appendingPathComponent("api/.git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: base.appendingPathComponent("Admin/public"), withIntermediateDirectories: true)
        try "<?php".write(to: base.appendingPathComponent("Admin/public/index.php"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: base.appendingPathComponent("vendor/x"), withIntermediateDirectories: true)
        try fm.createDirectory(at: base.appendingPathComponent("vazia"), withIntermediateDirectories: true)
        try fm.createDirectory(at: base.appendingPathComponent("blog"), withIntermediateDirectories: true)
        try "<html>".write(to: base.appendingPathComponent("blog/index.html"), atomically: true, encoding: .utf8)

        let found = SubdomainDiscovery.suggestions(for: project, in: service.projects)
        XCTAssertEqual(found.map(\.name), ["admin", "api", "blog"])
        XCTAssertEqual(found.first?.folder, "Admin/public")
        XCTAssertTrue(found[1].isGitRepository)

        // O que já virou subdomínio sai das sugestões.
        _ = try await service.setSubdomains([found[1].subdomain], for: project)
        let saved = try XCTUnwrap(service.projects.first { $0.name == "loja" })
        XCTAssertEqual(SubdomainDiscovery.suggestions(for: saved, in: service.projects).map(\.name), ["admin", "blog"])

        // Domínio extra de outro projeto aparece como já atendido.
        let talk = Project(name: "talk", path: "/x", documentRoot: "", extraDomains: ["talk.loja.lab", "talk.outro.lab"])
        XCTAssertEqual(SubdomainDiscovery.taken(for: saved, in: service.projects + [talk]), [.init(host: "talk.loja.lab", owner: "talk")])
    }

    func testFindsRegisteredHosts() async throws {
        XCTAssertEqual(RegisteredHosts.hosts(in: """
        127.0.0.1 erp.connect.lab www.connect.lab connect.lab
        server_name *.connect.lab studio.connect.lab;
        CONNECT_JOB_HOST=https://Studio.Moves.lab/x
        phpmyadmin.lab foo.lab.example.com a-b.c.lab.
        """), ["erp.connect.lab", "www.connect.lab", "studio.connect.lab", "studio.moves.lab", "a-b.c.lab"])

        let etc = root.appendingPathComponent("etc")
        let infra = root.appendingPathComponent("infra/nginx/conf.d")
        try FileManager.default.createDirectory(at: etc, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: infra, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("infra/node_modules"), withIntermediateDirectories: true)
        try "127.0.0.1 localhost\n".write(to: etc.appendingPathComponent("hosts"), atomically: true, encoding: .utf8)
        try "127.0.0.1 erp.connect.lab api.connect.lab\n".write(to: etc.appendingPathComponent("hosts.backup-codelab-20261213"), atomically: true, encoding: .utf8)
        try "server_name app.connect.lab;".write(to: infra.appendingPathComponent("connect.conf"), atomically: true, encoding: .utf8)
        try "x.connect.lab".write(to: root.appendingPathComponent("infra/node_modules/a.json"), atomically: true, encoding: .utf8)

        var hosts = RegisteredHosts()
        hosts.scanHostsFiles(in: etc)
        hosts.scanFolder(root.appendingPathComponent("infra"), source: "ambiente lab-infrastructure")
        XCTAssertEqual(hosts.hosts, ["api.connect.lab", "app.connect.lab", "erp.connect.lab"])
        XCTAssertEqual(hosts.sources["erp.connect.lab"], ["backup do /etc/hosts"])

        var connect = Project(name: "connect", path: "/c", documentRoot: "", upstream: "http://connect-erp-app-1:80", dockerNetwork: "lab-network")
        connect.subdomains = [Subdomain(name: "api", kind: .proxy, target: "http://connect-api:80")]
        hosts.add("talk.connect.lab", source: "/etc/hosts")
        hosts.add("www.connect.lab", source: "/etc/hosts")
        let talk = Project(name: "talk", path: "/t", documentRoot: "", extraDomains: ["talk.connect.lab"])
        let found = SubdomainDiscovery.registered(for: connect, in: [connect, talk], hosts: hosts)
        XCTAssertEqual(found.map(\.name), ["app", "erp"], "sem o que já é subdomínio, www ou de outro projeto")
        XCTAssertEqual(RegisteredHosts.summary(["a", "b", "c", "d", "e"]), "a · b · c · +2")
    }

    func testSubdomainValidation() async throws {
        let (project, _) = try await service.create(NewProjectRequest(name: "loja", parentFolder: root.appendingPathComponent("projects")))
        let bad: [[Subdomain]] = [
            [Subdomain(name: "www", kind: .redirect, target: "https://x.com")],
            [Subdomain(name: "a.b", kind: .redirect, target: "https://x.com")],
            [Subdomain(name: "api", kind: .redirect, target: "javascript:alert(1)")],
            [Subdomain(name: "api", kind: .redirect, target: "https://x.com/\"$1")],
            [Subdomain(name: "api", kind: .proxy, target: "http://x/;rm")],
            [Subdomain(name: "api", kind: .folder, target: "/etc")],
            [Subdomain(name: "api", kind: .folder, target: "../../fora")],
            [Subdomain(name: "api", kind: .folder, target: "")],
            [Subdomain(name: "api", kind: .redirect, target: "https://x.com"), Subdomain(name: "api", kind: .redirect, target: "https://y.com")],
        ]
        for list in bad {
            do {
                _ = try await service.setSubdomains(list, for: project)
                XCTFail("deveria recusar \(list)")
            } catch {}
        }
        XCTAssertNil(service.projects.first?.subdomains)
    }

    func testFileBrowserSortsFoldersFirst() throws {
        let dir = root.appendingPathComponent("browse")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("zeta"), withIntermediateDirectories: true)
        try "a".write(to: dir.appendingPathComponent("alpha.php"), atomically: true, encoding: .utf8)
        try "h".write(to: dir.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try FileBrowser.list(dir).map(\.name), ["zeta", "alpha.php"])
        XCTAssertEqual(try FileBrowser.list(dir, showHidden: true).map(\.name), ["zeta", ".env", "alpha.php"])
    }
}

final class ProjectContainersTests: XCTestCase {
    func testOneContainerPerProjectNamedAfterIt() {
        let yaml = ProjectContainers.composeFile(for: [
            Project(name: "agenda-escolar", path: "/Users/dj/Sites/agenda escolar", documentRoot: "public", phpVersion: .php84),
            Project(name: "blog", path: "/Users/dj/Sites/blog", documentRoot: "", phpVersion: .php81),
        ])
        XCTAssertTrue(yaml.contains("  agenda-escolar:\n    image: codelab-php:8.4\n    container_name: agenda-escolar"))
        XCTAssertTrue(yaml.contains("  blog:\n    image: codelab-php:8.1"))
        XCTAssertTrue(yaml.contains("working_dir: \"/Users/dj/Sites/agenda escolar\""))
        XCTAssertTrue(yaml.contains("      - \"./generated/ca:/codelab/ca:ro\""), "Containers montam a CA local para confiar nos sites .lab.")
        XCTAssertEqual(ProjectContainers.composeFile(for: []).contains("services: {}"), true)
    }

    func testVirtualHostPointsToProjectContainer() throws {
        let conf = try VirtualHostBuilder.configuration(for: Project(name: "blog", path: "/x/blog", documentRoot: ""), hasCertificate: false)
        XCTAssertTrue(conf.contains("proxy:fcgi://blog:9000"))
    }

    func testReservedServiceNames() {
        for name in ["db", "httpd", "dns", "php83"] { XCTAssertThrowsError(try ProjectName.validate(name), name) }
    }

    func testParsesAllComposeProjects() {
        let output = """
        {"Names":"lab-nginx","Image":"nginx","State":"running","Status":"Up 2 hours","Ports":"0.0.0.0:80->80/tcp","Labels":"com.docker.compose.project=lab-infrastructure,com.docker.compose.project.working_dir=/Users/dj/lab"}
        {"Names":"moves","Image":"php","State":"exited","Status":"Exited (0)","Ports":"","Labels":"com.docker.compose.project=moves"}
        {"Names":"solto","Image":"redis","State":"running","Status":"Up","Ports":"","Labels":""}
        """
        let envs = ComposeProject.parse(output)
        XCTAssertEqual(envs.map(\.name), ["(avulsos)", "lab-infrastructure", "moves"])
        XCTAssertEqual(envs[1].workingDirectory, "/Users/dj/lab")
        XCTAssertTrue(envs[1].isRunning)
        XCTAssertFalse(envs[2].isRunning)
    }

    func testShellScriptQuotesPaths() {
        let project = Project(name: "blog", path: "/Users/dj/it's", documentRoot: "")
        let script = ProjectShell.commandScript(for: project, dockerPath: "/usr/local/bin/docker")
        XCTAssertTrue(script.contains("exec '/usr/local/bin/docker' 'exec' '-it' '-w' '/Users/dj/it'\\''s' 'blog' 'bash'"))
    }
}

final class DockerAppTests: XCTestCase {
    let connect = Project(name: "connect", path: "/Volumes/SSD/Development/Projects/connect", documentRoot: "",
                          upstream: "http://connect-erp-app-1:80", dockerNetwork: "lab-network", websocket: true)

    func testProxyVirtualHost() throws {
        let conf = try VirtualHostBuilder.configuration(for: connect, hasCertificate: true, httpsPort: 8743)
        XCTAssertTrue(conf.contains("ServerAlias www.connect.lab *.connect.lab"))
        XCTAssertTrue(conf.contains("ProxyPass / http://connect-erp-app-1:80/"))
        XCTAssertTrue(conf.contains("RewriteRule ^/(.*) ws://connect-erp-app-1:80/$1 [P,L]"))
        XCTAssertTrue(conf.contains("RequestHeader set X-Forwarded-Proto \"https\""))
        XCTAssertFalse(conf.contains("DocumentRoot"))
        XCTAssertFalse(conf.contains("proxy:fcgi"))
    }

    func testDockerAppSubdomains() throws {
        var app = connect
        app.subdomains = [Subdomain(name: "api", kind: .proxy, target: "http://connect-api:8080")]
        let conf = try VirtualHostBuilder.configuration(for: app, hasCertificate: true, httpsPort: 8743)
        XCTAssertTrue(conf.contains("<VirtualHost *:443>\n    ServerName api.connect.lab"))
        XCTAssertTrue(conf.contains("ProxyPass / http://connect-api:8080/"))
        XCTAssertTrue(conf.contains("SSLCertificateFile \"/usr/local/apache2/conf/certs/connect.pem\""))
        app.subdomains = [Subdomain(name: "api", kind: .folder, target: "/p/api")]
        XCTAssertThrowsError(try VirtualHostBuilder.configuration(for: app, hasCertificate: true))
    }

    func testOldRegistryHasNoSubdomains() throws {
        let json = #"{"id":"7E1D4C2A-1111-4222-8333-944455556666","name":"loja","path":"/x","documentRoot":"","phpVersion":"8.3","createdAt":"2026-12-13T10:00:00Z"}"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        XCTAssertNil(try decoder.decode(Project.self, from: Data(json.utf8)).subdomains)
    }

    func testComposeJoinsNetworkWithoutPHPContainer() {
        let yaml = ProjectContainers.composeFile(for: [connect])
        XCTAssertFalse(yaml.contains("container_name: connect"))
        XCTAssertTrue(yaml.contains("  httpd:\n    networks:\n      default:\n        gw_priority: 100\n      lab-network: {}"))
        XCTAssertTrue(yaml.contains("aliases: [codelab-mailpit]"))
        XCTAssertTrue(yaml.contains("networks:\n  lab-network:\n    external: true"))
    }

    func testRejectsBadUpstream() {
        XCTAssertThrowsError(try VirtualHostBuilder.validate(upstream: "http://x/\";rm"))
        XCTAssertNoThrow(try VirtualHostBuilder.validate(upstream: "http://moves-app-1:80"))
    }

    func testOldRegistryStillDecodes() throws {
        let json = #"[{"id":"7E1D4C2A-1111-4222-8333-944455556666","name":"loja","path":"/x","documentRoot":"","phpVersion":"8.3","createdAt":"2026-12-13T10:00:00Z"}]"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let projects = try decoder.decode([Project].self, from: Data(json.utf8))
        XCTAssertNil(projects[0].upstream)
        XCTAssertFalse(projects[0].isDockerApp)
    }

    func testExtraDomainsGoIntoVhostAndCertificate() throws {
        let talk = Project(name: "talk", path: "/p/talk", documentRoot: "public", extraDomains: ["talk.connect.lab"])
        XCTAssertTrue(talk.hasPriority)
        XCTAssertTrue(talk.certificateHosts.contains("talk.connect.lab"))
        let conf = try VirtualHostBuilder.configuration(for: talk, hasCertificate: true)
        XCTAssertTrue(conf.contains("ServerAlias www.talk.lab *.talk.lab talk.connect.lab"))
        XCTAssertFalse(Project(name: "loja", path: "/x", documentRoot: "").hasPriority)
        XCTAssertTrue(conf.contains("<Proxy \"fcgi://talk:9000\">\n    ProxySet flushpackets=on"))
    }

    func testExtraDomainValidation() {
        XCTAssertNoThrow(try ExtraDomain.validate("talk.connect.lab"))
        XCTAssertNoThrow(try ExtraDomain.validate("api.loja.lab"))
        XCTAssertThrowsError(try ExtraDomain.validate("talk.connect.com"))
        XCTAssertThrowsError(try ExtraDomain.validate("Talk.lab"))
        XCTAssertThrowsError(try ExtraDomain.validate("a b.lab"))
        XCTAssertThrowsError(try ExtraDomain.validate("mail.lab"))
        XCTAssertThrowsError(try ExtraDomain.validate("x.lab\"\nInclude /etc"))
    }

    func testServicesAnswerMailpitAlias() {
        XCTAssertTrue(VirtualHostBuilder.servicesConfiguration().contains("ServerAlias mailpit.lab"))
        XCTAssertTrue(CertificateManager.serviceHosts.contains("mailpit.lab"))
    }

    func testPrerequisiteTerminalScript() {
        let script = Prerequisites.terminalScript(for: [.homebrew, .docker, .mkcert])
        XCTAssertTrue(script.contains("Homebrew/install/HEAD/install.sh"))
        XCTAssertTrue(script.contains("brew install --cask docker-desktop"))
        XCTAssertTrue(script.contains("brew install mkcert nss"))
        XCTAssertFalse(script.contains("brew install git"))
        let onlyGit = Prerequisites.terminalScript(for: [.git])
        XCTAssertFalse(onlyGit.contains("install.sh"))
        XCTAssertTrue(onlyGit.contains("brew install git"))
    }

    func testPrerequisiteReport() {
        let report = PrerequisiteReport(installed: [.homebrew, .git], dockerInstalledButStopped: false)
        XCTAssertEqual(report.missing, [.docker, .mkcert])
        XCTAssertFalse(report.isComplete)
    }

    func testAssistantCommands() {
        let project = Project(name: "loja", path: "/Users/x/Sites/loja da ana", documentRoot: "public", database: "loja_db")
        XCTAssertEqual(AIAssistant.claude.arguments(for: .ask), [])
        XCTAssertEqual(AIAssistant.claude.arguments(for: .acceptEdits), ["--permission-mode", "acceptEdits"])
        XCTAssertEqual(AIAssistant.codex.arguments(for: .everything), ["--dangerously-bypass-approvals-and-sandbox"])
        let script = AIAssistant.claude.commandScript(for: project, executablePath: "/opt/homebrew/bin/claude", level: .acceptEdits, dockerPath: "/usr/local/bin/docker")
        XCTAssertTrue(script.contains("cd '/Users/x/Sites/loja da ana' || exit 1"))
        XCTAssertTrue(script.contains("exec '/opt/homebrew/bin/claude' '--permission-mode' 'acceptEdits'"))
        XCTAssertTrue(script.contains("exec -w /Users/x/Sites/loja da ana loja"))
    }

    func testOldSettingsDecodeWithoutAIPermission() throws {
        let json = #"{"projectsRoot":"/x","defaultParentFolder":"/x/Sites","editorBundleID":"a","dbRootPassword":"root","httpPort":80,"httpsPort":443,"dbPort":3306,"dnsPort":1053}"#
        let settings = try JSONDecoder().decode(CodeLabSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.aiPermissionLevel, .ask)
    }

    func testGitWebURL() {
        XCTAssertEqual(GitInfo(remote: "git@github.com:djalmamartins/talk.git", branch: nil, changedFiles: 0).webURL?.absoluteString, "https://github.com/djalmamartins/talk")
        XCTAssertEqual(GitInfo(remote: "https://user:tok@github.com/djalmamartins/realizze.git", branch: nil, changedFiles: 0).webURL?.absoluteString, "https://github.com/djalmamartins/realizze")
        XCTAssertEqual(GitInfo(remote: "https://github.com/djalmamartins/CodeLab", branch: nil, changedFiles: 0).shortName, "djalmamartins/CodeLab")
        XCTAssertNil(GitInfo(remote: nil, branch: nil, changedFiles: 0).webURL)
    }

    func testPreferWWWRedirect() throws {
        var project = Project(name: "realizze", path: "/p/realizze", documentRoot: "public")
        XCTAssertFalse(try VirtualHostBuilder.configuration(for: project, hasCertificate: true).contains("www.realizze.lab%1"))
        project.preferWWW = true
        let conf = try VirtualHostBuilder.configuration(for: project, hasCertificate: true, httpsPort: 443)
        XCTAssertTrue(conf.contains("RewriteCond %{HTTP_HOST} ^realizze\\.lab(:[0-9]+)?$ [NC]"))
        XCTAssertTrue(conf.contains("RewriteRule ^ https://www.realizze.lab%1%{REQUEST_URI} [R=302,L]"))
        let plain = try VirtualHostBuilder.configuration(for: { var p = Project(name: "a-b", path: "/p", documentRoot: ""); p.preferWWW = true; return p }(), hasCertificate: false)
        XCTAssertTrue(plain.contains("^a\\-b\\.lab"))
        XCTAssertTrue(plain.contains("http://www.a-b.lab%1"))
    }

    func testDefaultParentMustBeInsideRoot() {
        var settings = CodeLabSettings(projectsRoot: "/Volumes/SSD/Development", defaultParentFolder: "/Volumes/SSD/Users/x/Sites")
        XCTAssertFalse(settings.isDefaultParentInsideRoot)
        XCTAssertEqual(settings.effectiveParentFolder, "/Volumes/SSD/Development")
        settings.defaultParentFolder = "/Volumes/SSD/Development/Projects"
        XCTAssertTrue(settings.isDefaultParentInsideRoot)
        settings.defaultParentFolder = "/Volumes/SSD/DevelopmentOld"
        XCTAssertFalse(settings.isDefaultParentInsideRoot)
    }
}
