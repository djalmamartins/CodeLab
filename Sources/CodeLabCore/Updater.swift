import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Atualização do app pelas releases do GitHub.
// Só versões publicadas como release (não rascunho, não pré-lançamento) chegam aos usuários:
// um commit no meio do caminho nunca vira atualização.

/// Versão no formato 2.1.0 (aceita "v2.1", "2.1.0-beta" e ignora o sufixo).
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let parts: [Int]

    public init?(_ text: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.first == "v" || value.first == "V" { value.removeFirst() }
        let core = value.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? ""
        let numbers = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.count <= 4, numbers.allSatisfy({ $0 != nil }) else { return nil }
        var parts = numbers.compactMap { $0 }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    public var description: String {
        var shown = parts
        while shown.count < 3 { shown.append(0) }
        return shown.map(String.init).joined(separator: ".")
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) {
            let a = index < lhs.parts.count ? lhs.parts[index] : 0
            let b = index < rhs.parts.count ? rhs.parts[index] : 0
            if a != b { return a < b }
        }
        return false
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool { !(lhs < rhs) && !(rhs < lhs) }
}

/// Uma versão publicada no GitHub, com o instalador (DMG) que o app baixa.
public struct ReleaseInfo: Equatable, Sendable {
    public let version: AppVersion
    public let tag: String
    public let title: String
    public let notes: String
    public let pageURL: URL
    public let dmgURL: URL
    public let dmgSize: Int
    /// SHA-256 do DMG que o GitHub calcula no upload, quando disponível.
    public let sha256: String?

    public static func == (lhs: ReleaseInfo, rhs: ReleaseInfo) -> Bool { lhs.tag == rhs.tag && lhs.dmgURL == rhs.dmgURL }
}

public enum UpdateError: LocalizedError, Equatable {
    case network(String)
    case noInstaller(String)
    case invalidRelease(String)
    case checksumMismatch
    case signatureMismatch(String)
    case notInstalledApp
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .network(let detail):
            return "Não foi possível consultar as versões no GitHub: \(detail)"
        case .noInstaller(let tag):
            return "A versão \(tag) não tem o instalador .dmg anexado."
        case .invalidRelease(let detail):
            return "A versão publicada não pôde ser lida: \(detail)"
        case .checksumMismatch:
            return "O arquivo baixado não confere com o publicado no GitHub. Nada foi trocado."
        case .signatureMismatch(let detail):
            return "O app baixado não tem a mesma assinatura deste CodeLab, então não foi instalado. \(detail)"
        case .notInstalledApp:
            return "Esta cópia do CodeLab não está num pacote .app (por exemplo, rodando pelo swift run). Instale pelo DMG para receber atualizações."
        case .installFailed(let detail):
            return "Não foi possível instalar a atualização: \(detail)"
        }
    }
}

/// Consulta a última release do repositório.
public struct UpdateChecker: Sendable {
    public static let defaultRepository = "djalmamartins/CodeLab"

    public let repository: String
    private let fetch: @Sendable (URLRequest) async throws -> (Data, Int)

    public init(repository: String = UpdateChecker.defaultRepository) {
        self.repository = repository
        self.fetch = { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    /// Para os testes: troca a rede por uma resposta pronta.
    init(repository: String, fetch: @escaping @Sendable (URLRequest) async throws -> (Data, Int)) {
        self.repository = repository
        self.fetch = fetch
    }

    /// Última versão estável publicada (o GitHub já ignora rascunhos e pré-lançamentos em /latest).
    public func latestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CodeLab-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let data: Data
        let status: Int
        do {
            (data, status) = try await fetch(request)
        } catch {
            throw UpdateError.network(error.localizedDescription)
        }
        guard status == 200 else {
            throw UpdateError.network(status == 404 ? "nenhuma versão publicada" : "resposta \(status)")
        }
        return try Self.parse(data)
    }

    /// A release mais nova, quando ela é maior que `current`; nil quando já está atualizado.
    public func availableUpdate(current: AppVersion) async throws -> ReleaseInfo? {
        let latest = try await latestRelease()
        return latest.version > current ? latest : nil
    }

    static func parse(_ data: Data) throws -> ReleaseInfo {
        struct Asset: Decodable {
            let name: String
            let size: Int
            let browser_download_url: URL
            let digest: String?
        }
        struct Release: Decodable {
            let tag_name: String
            let name: String?
            let body: String?
            let html_url: URL
            let assets: [Asset]
        }
        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: data)
        } catch {
            throw UpdateError.invalidRelease(error.localizedDescription)
        }
        guard let version = AppVersion(release.tag_name) else {
            throw UpdateError.invalidRelease("a tag \(release.tag_name) não é um número de versão")
        }
        guard let dmg = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }) else {
            throw UpdateError.noInstaller(release.tag_name)
        }
        var sha256: String?
        if let digest = dmg.digest, digest.hasPrefix("sha256:") {
            sha256 = String(digest.dropFirst("sha256:".count)).lowercased()
        }
        let title = release.name.flatMap { $0.isEmpty ? nil : $0 } ?? "CodeLab \(version)"
        return ReleaseInfo(
            version: version,
            tag: release.tag_name,
            title: title,
            notes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            pageURL: release.html_url,
            dmgURL: dmg.browser_download_url,
            dmgSize: dmg.size,
            sha256: sha256
        )
    }
}

/// Baixa o DMG, confere o arquivo e a assinatura, e troca o app instalado por um script
/// que espera o CodeLab fechar, substitui o pacote e abre a versão nova.
public struct UpdateInstaller: Sendable {
    public let runner: CommandRunning
    /// O pacote CodeLab.app que está rodando (Bundle.main.bundleURL).
    public let installedApp: URL

    public init(installedApp: URL, runner: CommandRunning = ProcessRunner()) {
        self.installedApp = installedApp
        self.runner = runner
    }

    /// Prepara tudo e devolve o script que faz a troca. O app chama `launch(_:)` e depois se encerra.
    public func prepare(_ release: ReleaseInfo, progress: @Sendable (String) -> Void = { _ in }) async throws -> URL {
        guard installedApp.pathExtension == "app" else { throw UpdateError.notInstalledApp }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("CodeLab-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        progress("Baixando \(release.title)…")
        let dmg = work.appendingPathComponent("CodeLab.dmg")
        try await download(release.dmgURL, to: dmg)

        if let expected = release.sha256 {
            progress("Conferindo o arquivo…")
            let result = try await runner.run("/usr/bin/shasum", ["-a", "256", dmg.path])
            let actual = result.stdout.split(separator: " ").first.map { String($0).lowercased() }
            guard result.succeeded, actual == expected else { throw UpdateError.checksumMismatch }
        }

        progress("Abrindo o instalador…")
        let mount = work.appendingPathComponent("volume", isDirectory: true)
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try await checked("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { _ = try? ProcessRunner.runBlocking("/usr/bin/hdiutil", ["detach", mount.path, "-force"], cwd: nil, input: nil) }

        guard let name = try fm.contentsOfDirectory(atPath: mount.path).first(where: { $0.hasSuffix(".app") }) else {
            throw UpdateError.installFailed("o DMG não tem um app dentro.")
        }
        let newApp = mount.appendingPathComponent(name, isDirectory: true)

        progress("Conferindo a assinatura…")
        try await verifySameSigner(newApp)
        try verifyBundle(newApp, expected: release.version)

        // Copia para o mesmo volume do app instalado, para a troca ser um rename rápido.
        progress("Preparando a troca…")
        let staged = installedApp.deletingLastPathComponent()
            .appendingPathComponent(".CodeLab-update-\(release.version).app", isDirectory: true)
        if fm.fileExists(atPath: staged.path) { try fm.removeItem(at: staged) }
        try await checked("/usr/bin/ditto", [newApp.path, staged.path])

        let script = work.appendingPathComponent("install.sh")
        try Self.swapScript(staged: staged, target: installedApp, pid: ProcessInfo.processInfo.processIdentifier, work: work)
            .write(to: script, atomically: true, encoding: .utf8)
        return script
    }

    /// Inicia o script em segundo plano. Ele espera o app fechar antes de trocar.
    public func launch(_ script: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// O app novo precisa satisfazer a "designated requirement" do app atual: mesmo
    /// identificador e mesmo certificado (CodeLab Local). Assim ninguém troca o CodeLab por outro app.
    func verifySameSigner(_ newApp: URL) async throws {
        let current = try await runner.run("/usr/bin/codesign", ["-d", "-r-", installedApp.path])
        let text = current.stdout + "\n" + current.stderr
        guard current.succeeded, let requirement = Self.designatedRequirement(in: text) else {
            throw UpdateError.signatureMismatch("Não consegui ler a assinatura do app instalado.")
        }
        if requirement.contains("cdhash") {
            throw UpdateError.signatureMismatch("Este CodeLab tem assinatura provisória (ad-hoc). Instale uma vez pelo DMG assinado com \"CodeLab Local\".")
        }
        let check = try await runner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R", requirement, newApp.path])
        guard check.succeeded else { throw UpdateError.signatureMismatch(check.combinedOutput) }
    }

    func verifyBundle(_ newApp: URL, expected: AppVersion) throws {
        let plistURL = newApp.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw UpdateError.installFailed("o app baixado não tem Info.plist.")
        }
        let installedPlist = (try? Data(contentsOf: installedApp.appendingPathComponent("Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        if let identifier = installedPlist?["CFBundleIdentifier"] as? String, identifier != plist["CFBundleIdentifier"] as? String {
            throw UpdateError.signatureMismatch("O identificador do app é outro.")
        }
        let shortVersion = (plist["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        guard shortVersion == expected else {
            throw UpdateError.installFailed("o app dentro do DMG é da versão \(shortVersion?.description ?? "?"), esperava \(expected).")
        }
    }

    /// Extrai o texto depois de "designated =>" da saída de `codesign -d -r-`.
    static func designatedRequirement(in output: String) -> String? {
        for line in output.split(separator: "\n") {
            guard let range = line.range(of: "designated =>") else { continue }
            let requirement = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            return requirement.isEmpty ? nil : "=" + requirement
        }
        return nil
    }

    /// Espera o processo do app terminar, troca o pacote (guardando o antigo até dar certo) e reabre.
    static func swapScript(staged: URL, target: URL, pid: Int32, work: URL) -> String {
        func quoted(_ url: URL) -> String { "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let backup = target.deletingLastPathComponent().appendingPathComponent(".CodeLab-anterior.app")
        return """
        #!/bin/bash
        # Gerado pelo CodeLab para instalar uma atualização.
        NEW=\(quoted(staged))
        TARGET=\(quoted(target))
        OLD=\(quoted(backup))
        for _ in $(seq 1 120); do kill -0 \(pid) 2>/dev/null || break; sleep 0.5; done
        # Se o app não fechou sozinho, fecha agora: trocar o pacote com ele aberto faria o "open"
        # abaixo só trazer a versão antiga para a frente.
        if kill -0 \(pid) 2>/dev/null; then
          kill -TERM \(pid) 2>/dev/null
          for _ in $(seq 1 20); do kill -0 \(pid) 2>/dev/null || break; sleep 0.5; done
          kill -KILL \(pid) 2>/dev/null
          sleep 1
        fi
        rm -rf "$OLD"
        if mv "$TARGET" "$OLD" && mv "$NEW" "$TARGET"; then
          rm -rf "$OLD"
        else
          [ -d "$TARGET" ] || mv "$OLD" "$TARGET"
          rm -rf "$NEW"
        fi
        xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
        open "$TARGET"
        rm -rf \(quoted(work))

        """
    }

    private func download(_ url: URL, to destination: URL) async throws {
        var request = URLRequest(url: url)
        request.setValue("CodeLab-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        do {
            let (temporary, response) = try await URLSession.shared.download(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError.network("download respondeu \((response as? HTTPURLResponse)?.statusCode ?? 0)")
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError.network(error.localizedDescription)
        }
    }

    private func checked(_ executable: String, _ arguments: [String]) async throws {
        let result = try await runner.run(executable, arguments)
        guard result.succeeded else { throw UpdateError.installFailed(result.combinedOutput) }
    }
}
