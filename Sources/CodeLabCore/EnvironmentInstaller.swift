import Foundation

/// Copia os arquivos do ambiente Docker (que vêm dentro do app) para a pasta de suporte,
/// sem tocar no que é gerado (sites, certificados, logs).
public struct EnvironmentInstaller: Sendable {
    public let template: URL
    public let paths: CodeLabPaths

    public init(template: URL, paths: CodeLabPaths) {
        self.template = template
        self.paths = paths
    }

    public func install(settings: CodeLabSettings) throws {
        let fm = FileManager.default
        let destination = paths.environmentDirectory
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        for item in try fm.contentsOfDirectory(atPath: template.path) where !["generated", ".env", ".DS_Store"].contains(item) {
            let source = template.appendingPathComponent(item)
            let target = destination.appendingPathComponent(item)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: source, to: target)
        }
        for dir in [paths.sitesDirectory, paths.certsDirectory, paths.logsDirectory] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try writeDotEnv(settings: settings)
    }

    public func writeDotEnv(settings: CodeLabSettings) throws {
        try settings.dotEnv.write(to: paths.environmentDirectory.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
    }
}
