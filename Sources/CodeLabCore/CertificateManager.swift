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
        return certificateURL(name)
    }

    public func issue(for project: Project) async throws {
        try await issue(name: project.name, hosts: [project.domain] + project.aliases)
    }

    public func issueServicesCertificate() async throws {
        try await issue(name: "_services", hosts: ["phpmyadmin.lab", "mail.lab"])
    }

    public func removeCertificate(named name: String) {
        try? FileManager.default.removeItem(at: certificateURL(name))
        try? FileManager.default.removeItem(at: keyURL(name))
    }
}
