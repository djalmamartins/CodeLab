import Foundation

public actor CertificateInspector {
    public init() {}

    public func environment() -> CertificateEnvironmentStatus {
        let mkcert = ["/opt/homebrew/bin/mkcert", "/usr/local/bin/mkcert"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }

        guard let mkcert else {
            return CertificateEnvironmentStatus(mkcertInstalled: false, caRoot: nil, rootCAExists: false)
        }

        let caRoot = run(mkcert, ["-CAROOT"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let exists = caRoot.map { FileManager.default.fileExists(atPath: "\($0)/rootCA.pem") } ?? false
        return CertificateEnvironmentStatus(mkcertInstalled: true, caRoot: caRoot, rootCAExists: exists)
    }

    public func project(_ project: LocalProject) -> ProjectCertificateStatus {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)")
        let cert = root.appendingPathComponent("\(project.domain).pem").path
        let key = root.appendingPathComponent("\(project.domain)-key.pem").path
        return ProjectCertificateStatus(
            projectName: project.name,
            domain: project.primaryDomain,
            certificatePath: cert,
            keyPath: key,
            certificateExists: FileManager.default.fileExists(atPath: cert),
            keyExists: FileManager.default.fileExists(atPath: key)
        )
    }

    private func run(_ executable: String, _ arguments: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    }
}
