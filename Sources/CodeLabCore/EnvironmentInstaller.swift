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

    /// Devolve true quando algum arquivo do ambiente mudou (por exemplo, depois de atualizar o app),
    /// para o app avisar que é preciso reiniciar o ambiente para aplicar.
    @discardableResult
    public func install(settings: CodeLabSettings) throws -> Bool {
        let fm = FileManager.default
        let before = fingerprint(of: paths.environmentDirectory)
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
        // Primeira instalação não conta como mudança.
        return before != nil && before != fingerprint(of: destination)
    }

    /// Conteúdo dos arquivos copiados do app (sem generated e .env), para comparar antes e depois.
    func fingerprint(of directory: URL) -> [String: Data]? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.appendingPathComponent("compose.yaml").path),
              let enumerator = fm.enumerator(atPath: directory.path) else { return nil }
        var files: [String: Data] = [:]
        for case let relative as String in enumerator {
            let top = relative.split(separator: "/").first.map(String.init) ?? relative
            if ["generated", ".env", ".DS_Store"].contains(top) || relative.hasSuffix(".DS_Store") { continue }
            let url = directory.appendingPathComponent(relative)
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                files[relative] = try? Data(contentsOf: url)
            }
        }
        return files
    }

    public func writeDotEnv(settings: CodeLabSettings) throws {
        try settings.dotEnv.write(to: paths.environmentDirectory.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
    }
}
