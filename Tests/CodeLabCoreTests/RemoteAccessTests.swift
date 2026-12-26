import XCTest
@testable import CodeLabCore

final class RemoteAccessTests: XCTestCase {
    func testStatusLines() {
        let login = RemoteAccessStatus.parse(#"{"state":"login","authURL":"https://login.tailscale.com/a/abc"}"#)
        XCTAssertEqual(login?.loginURL?.absoluteString, "https://login.tailscale.com/a/abc")
        let running = RemoteAccessStatus.parse(#"{"state":"running","address":"100.101.5.7","network":"conta@exemplo.com"}"#)
        XCTAssertEqual(running, RemoteAccessStatus(state: .running, address: "100.101.5.7", network: "conta@exemplo.com"))
        XCTAssertNil(running?.loginURL)
        XCTAssertNil(RemoteAccessStatus.parse("aviso qualquer"))
        XCTAssertNil(RemoteAccessStatus(state: .login, authURL: "file:///etc/passwd").loginURL)
    }

    func testControlURL() {
        XCTAssertTrue(RemoteAccess.normalizedControlURL("  ").valid)
        XCTAssertNil(RemoteAccess.normalizedControlURL("").value)
        XCTAssertEqual(RemoteAccess.normalizedControlURL(" https://hs.exemplo.com/ ").value, "https://hs.exemplo.com")
        for bad in ["hs.exemplo.com", "ftp://x", "https://", "https://u:p@x"] {
            XCTAssertFalse(RemoteAccess.normalizedControlURL(bad).valid, bad)
        }
    }

    func testSettingsDependOnLANSharing() throws {
        var settings = CodeLabSettings()
        settings.remoteAccess = true
        XCTAssertFalse(settings.isRemoteAccessEnabled)
        settings.lanSharing = true
        XCTAssertTrue(settings.isRemoteAccessEnabled)
    }

    func testManifestCarriesRemoteEndpointOnlyWhenConnected() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = try ProjectService(paths: CodeLabPaths(supportDirectory: root))
        service.lanAddressProvider = { ["10.0.0.10"] }
        var settings = service.settings
        settings.lanSharing = true
        try service.updateSettings(settings)
        service.refreshLANAddress()
        let running = RemoteAccessStatus(state: .running, address: "100.101.5.7", network: "conta")

        var manifest = await service.lanManifest(serverName: "Mac", registered: RegisteredHosts(), remote: .off)
        XCTAssertNil(manifest.remote)
        XCTAssertEqual(manifest.endpoints?.map(\.address), ["10.0.0.10"])

        try service.setRemoteAccess(true, controlURL: "https://hs.exemplo.com")
        manifest = await service.lanManifest(serverName: "Mac", registered: RegisteredHosts(), remote: running)
        XCTAssertEqual(manifest.endpoints?.map(\.address), ["10.0.0.10", "100.101.5.7"])
        XCTAssertEqual(manifest.endpoints?.last?.httpsPort, 47843)
        XCTAssertEqual(manifest.remote, .init(address: "100.101.5.7", network: "conta", controlURL: "https://hs.exemplo.com"))
        XCTAssertEqual(service.remoteForwards, [47801: 47801, 47880: 47980, 47843: 47943])
    }

    /// Um auxiliar de mentira: confere argumentos, situação, sair da conta (volta sozinho) e desligar.
    func testHelperLifecycle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("codelab-remote")
        try """
        #!/bin/sh
        echo "$@" >> "\(root.path)/args"
        echo '{"state":"running","address":"100.101.5.7"}'
        while read line; do [ "$line" = logout ] && exit 0; done
        echo fim >> "\(root.path)/args"
        """.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)

        let seen = Seen()
        let access = RemoteAccess(restartDelay: 0.1)
        access.onChange = { seen.append($0.state) }
        let configuration = RemoteAccess.Configuration(helper: helper, directory: root.appendingPathComponent("remote"), name: "Mac",
                                                       controlURL: nil, forwards: [47880: 47980, 47801: 47801])
        access.update(configuration)
        access.update(configuration) // repetido: não abre outro
        XCTAssertTrue(seen.wait { $0.last == .running })
        XCTAssertEqual(seen.all, [.starting, .running])
        access.logout()
        XCTAssertTrue(seen.wait { $0.filter { $0 == .running }.count == 2 })
        access.update(nil)
        XCTAssertTrue(seen.wait { $0.last == .off })

        let log = root.appendingPathComponent("args")
        let deadline = Date().addingTimeInterval(5)
        var lines: [Substring] = []
        while Date() < deadline, lines.last != "fim" {
            lines = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n")
            usleep(20_000)
        }
        let call = "--dir \(root.path)/remote --name Mac --forward 47801=47801 --forward 47880=47980"
        XCTAssertEqual(lines.map(String.init), [call, call, "fim"])
    }

    func testMissingHelperIsReported() {
        let seen = Seen()
        let access = RemoteAccess()
        access.onChange = { seen.append($0.state) }
        access.update(.init(helper: URL(fileURLWithPath: "/nao/existe"), directory: URL(fileURLWithPath: "/tmp"), name: "Mac", controlURL: nil, forwards: [:]))
        XCTAssertTrue(seen.wait { $0 == [.error] })
    }
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [RemoteAccessStatus.State] = []
    var all: [RemoteAccessStatus.State] { lock.withLock { states } }
    func append(_ state: RemoteAccessStatus.State) { lock.withLock { states.append(state) } }
    func wait(_ done: ([RemoteAccessStatus.State]) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if done(all) { return true }
            usleep(20_000)
        }
        return false
    }
}
