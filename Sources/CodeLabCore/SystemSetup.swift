import Foundation

/// Ajustes do macOS que precisam de senha de administrador. Cada um roda uma única vez.
public struct SystemSetup: Sendable {
    public let runner: CommandRunning
    public let resolverFile: URL

    public init(runner: CommandRunning, resolverFile: URL = URL(fileURLWithPath: "/etc/resolver/lab")) {
        self.runner = runner
        self.resolverFile = resolverFile
    }

    /// O macOS pergunta ao DNS do CodeLab (container dns, porta local) só pelos domínios .lab.
    public static func resolverContent(port: Int) -> String {
        "# Criado pelo CodeLab: *.lab responde 127.0.0.1\nnameserver 127.0.0.1\nport \(port)\n"
    }

    public func isResolverConfigured(port: Int) -> Bool {
        (try? String(contentsOf: resolverFile, encoding: .utf8)) == Self.resolverContent(port: port)
    }

    public func configureResolver(port: Int) async throws {
        let content = Self.resolverContent(port: port)
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-resolver-\(UUID().uuidString)")
        try content.write(to: staged, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: staged) }
        try await runAsAdministrator(script: """
        mkdir -p /etc/resolver
        cp '\(staged.path)' /etc/resolver/lab
        chmod 644 /etc/resolver/lab
        dscacheutil -flushcache || true
        killall -HUP mDNSResponder || true
        """)
    }

    /// Confia na autoridade certificadora do mkcert (o mesmo que `mkcert -install` faz no Keychain do sistema).
    public func trustCertificateAuthority(caRoot: URL) async throws {
        let rootCA = caRoot.appendingPathComponent("rootCA.pem").path
        if rootCA.contains("'") { throw CodeLabError.invalidPath(rootCA) }
        try await runAsAdministrator(script: """
        security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain '\(rootCA)'
        """)
    }

    public func isCertificateAuthorityTrusted(caRoot: URL) async -> Bool {
        let rootCA = caRoot.appendingPathComponent("rootCA.pem").path
        guard FileManager.default.fileExists(atPath: rootCA) else { return false }
        let result = try? await runner.run("/usr/bin/security", ["verify-cert", "-c", rootCA])
        return result?.succeeded ?? false
    }

    /// Roda um script como root pelo pedido de senha padrão do macOS. O script vai num
    /// arquivo temporário, então não há camadas de aspas para escapar (defeito da v1).
    func runAsAdministrator(script: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-admin-\(UUID().uuidString).sh")
        try ("#!/bin/sh\nset -e\n" + script + "\n").write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let escapedPath = file.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"/bin/sh \" & quoted form of \"\(escapedPath)\" with administrator privileges"
        let result = try await runner.run("/usr/bin/osascript", ["-e", appleScript])
        guard result.succeeded else {
            if result.stderr.contains("-128") { throw CodeLabError.commandFailed("Operação cancelada.") }
            throw CodeLabError.commandFailed(result.combinedOutput)
        }
    }
}
