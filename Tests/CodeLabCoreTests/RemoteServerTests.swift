@testable import CodeLabCore
import Foundation
import XCTest

final class RemoteServerTests: XCTestCase {
    let project = Project(name: "loja", path: "/Users/dj/Sites/loja", documentRoot: "public")

    func testValidation() throws {
        XCTAssertNoThrow(try RemoteServer(name: "Produção", host: "loja.com.br", user: "deploy").validate())
        XCTAssertNoThrow(try RemoteServer(name: "IP", host: "203.0.113.10", port: 2222, user: "root").validate())
        XCTAssertNoThrow(try RemoteServer(name: "v6", host: "2001:db8::1", user: "ubuntu").validate())
        let bad: [RemoteServer] = [
            RemoteServer(name: "", host: "loja.com.br", user: "deploy"),
            RemoteServer(name: "x", host: "-oProxyCommand=evil", user: "deploy"),
            RemoteServer(name: "x", host: "loja.com.br", user: "-oProxyCommand=evil"),
            RemoteServer(name: "x", host: "deploy@loja.com.br", user: "deploy"),
            RemoteServer(name: "x", host: "loja.com.br", port: 0, user: "deploy"),
            RemoteServer(name: "x", host: "loja.com.br", user: "deploy", keyPath: "id_rsa"),
            RemoteServer(name: "x", host: "loja.com.br", user: "deploy", remotePath: "/var\nrm -rf /"),
        ]
        for server in bad { XCTAssertThrowsError(try server.validate(), server.host + " " + server.user) }
    }

    func testKeyArguments() {
        let server = RemoteServer(name: "Produção", host: "loja.com.br", port: 2222, user: "deploy",
                                  keyPath: "~/.ssh/loja", remotePath: "/var/www/it's")
        let args = RemoteShell.sshArguments(for: server, home: "/Users/dj")
        XCTAssertEqual(Array(args.prefix(2)), ["-p", "2222"])
        XCTAssertTrue(args.contains("/Users/dj/.ssh/loja"))
        XCTAssertTrue(args.contains("IdentitiesOnly=yes"))
        XCTAssertTrue(args.contains("-t"))
        let host = args.firstIndex(of: "--")!
        XCTAssertEqual(args[host + 1], "loja.com.br")
        XCTAssertEqual(args[host - 1], "deploy")
        XCTAssertEqual(args.last, #"cd '/var/www/it'\''s' 2>/dev/null || echo 'Pasta /var/www/it'\''s não encontrada no servidor.'; exec "$SHELL" -l"#)
    }

    func testDefaultKeysAndHomeFolder() {
        let server = RemoteServer(name: "P", host: "loja.com.br", user: "deploy", remotePath: "~/apps/loja")
        let args = RemoteShell.sshArguments(for: server)
        XCTAssertFalse(args.contains("-i"))
        XCTAssertTrue(args.last!.hasPrefix("cd ~/'apps/loja' 2>/dev/null"))
        XCTAssertEqual(RemoteShell.sshArguments(for: RemoteServer(name: "P", host: "h", user: "u")).last, "h")
    }

    func testPasswordScript() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let server = RemoteServer(id: id, name: "Produção", host: "loja.com.br", user: "deploy", authentication: .password)
        let args = RemoteShell.sshArguments(for: server)
        XCTAssertTrue(args.contains("PreferredAuthentications=password,keyboard-interactive"))
        let askpass = RemoteShell.askpassScript(for: server)
        XCTAssertTrue(askpass.contains("find-generic-password -s 'CodeLab SSH' -a '11111111-2222-3333-4444-555555555555' -w"))
        let script = RemoteShell.commandScript(for: server, project: project, askpassPath: "/tmp/codelab-ssh/askpass")
        XCTAssertTrue(script.contains("export SSH_ASKPASS='/tmp/codelab-ssh/askpass'"))
        XCTAssertTrue(script.contains("export SSH_ASKPASS_REQUIRE=force"))
        XCTAssertTrue(script.contains("'/usr/bin/ssh' '-p' '22'"))
        XCTAssertFalse(script.contains("password\n"))
    }

    func testServiceSavesServersWithoutSecrets() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-servers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let paths = CodeLabPaths(supportDirectory: dir)
        try JSONFile<[Project]>(url: paths.projectsFile).save([project])
        let service = try ProjectService(paths: paths)
        let servers = [
            RemoteServer(name: " Produção ", host: " loja.com.br ", user: "deploy", keyPath: " ", remotePath: ""),
            RemoteServer(name: "Homologação", host: "hml.loja.com.br", user: "deploy", authentication: .password, keyPath: "~/.ssh/x"),
        ]
        let updated = try service.setServers(servers, for: project)
        XCTAssertEqual(updated.servers?.first?.name, "Produção")
        XCTAssertEqual(updated.servers?.first?.host, "loja.com.br")
        XCTAssertNil(updated.servers?.first?.keyPath)
        XCTAssertNil(updated.servers?.first?.remotePath)
        XCTAssertNil(updated.servers?.last?.keyPath)

        let reloaded = try ProjectService(paths: paths)
        XCTAssertEqual(reloaded.projects.first?.servers, updated.servers)

        XCTAssertThrowsError(try service.setServers(servers + [RemoteServer(name: "produção", host: "x.com", user: "u")], for: project))
        XCTAssertEqual(try service.setServers([], for: project).servers, nil)
    }

    func testOldProjectsFileStillLoads() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","name":"a","path":"/a","documentRoot":"","phpVersion":"8.3","createdAt":"2026-01-01T00:00:00Z"}]"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let projects = try decoder.decode([Project].self, from: Data(json.utf8))
        XCTAssertNil(projects.first?.servers)
    }
}
