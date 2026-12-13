import Foundation

/// Certificados HTTPS locais com mkcert (brew install mkcert).
public struct CertificateManager: Sendable {
    public let runner: CommandRunning
    public let certsDirectory: URL

    public init(runner: CommandRunning, certsDirectory: URL) {
        self.runner = runner
        self.certsDirectory = certsDirectory
    }

    public var mkcertPath: String? { ProcessRunner.locate("mkcert") }
    public var isAvailable: Bool { mkcertPath != nil }

    public func hasCertificate(named name: String) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: certificateURL(name).path) && fm.fileExists(atPath: keyURL(name).path)
    }

    /// Lista dos nomes cobertos pelo certificado, gravada ao lado dele.
    public func hostsURL(_ name: String) -> URL { certsDirectory.appendingPathComponent("\(name).hosts") }

    /// O certificado existe e cobre exatamente esses nomes? Certificados antigos, sem a lista, contam como desatualizados.
    public func hasCertificate(named name: String, covering hosts: [String]) -> Bool {
        guard hasCertificate(named: name),
              let saved = try? String(contentsOf: hostsURL(name), encoding: .utf8) else { return false }
        return Set(saved.split(separator: "\n").map(String.init)) == Set(hosts)
    }

    public func certificateURL(_ name: String) -> URL { certsDirectory.appendingPathComponent("\(name).pem") }
    public func keyURL(_ name: String) -> URL { certsDirectory.appendingPathComponent("\(name)-key.pem") }

    /// Pasta da autoridade certificadora local do mkcert.
    public func caRoot() async throws -> URL {
        guard let mkcert = mkcertPath else { throw CodeLabError.toolMissing("mkcert") }
        let result = try await runner.run(mkcert, ["-CAROOT"])
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
        return URL(fileURLWithPath: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), isDirectory: true)
    }

    /// Emite (ou renova) o certificado de um nome. `name` vira o nome do arquivo.
    @discardableResult
    public func issue(name: String, hosts: [String]) async throws -> URL {
        guard let mkcert = mkcertPath else { throw CodeLabError.toolMissing("mkcert") }
        try FileManager.default.createDirectory(at: certsDirectory, withIntermediateDirectories: true)
        let result = try await runner.run(mkcert, [
            "-cert-file", certificateURL(name).path,
            "-key-file", keyURL(name).path,
        ] + hosts)
        guard result.succeeded else { throw CodeLabError.commandFailed(result.combinedOutput) }
        try? hosts.joined(separator: "\n").write(to: hostsURL(name), atomically: true, encoding: .utf8)
        return certificateURL(name)
    }

    public func issue(for project: Project) async throws {
        try await issue(name: project.name, hosts: project.certificateHosts)
    }

    public static let serviceHosts = ["phpmyadmin.lab", "mail.lab", "mailpit.lab"]

    public func issueServicesCertificate() async throws {
        try await issue(name: "_services", hosts: Self.serviceHosts)
    }

    public func removeCertificate(named name: String) {
        try? FileManager.default.removeItem(at: certificateURL(name))
        try? FileManager.default.removeItem(at: keyURL(name))
        try? FileManager.default.removeItem(at: hostsURL(name))
    }
}
