import Foundation

/// Situação do acesso de fora da rede, como o auxiliar `codelab-remote` conta (uma linha JSON por mudança).
public struct RemoteAccessStatus: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case off, starting, login, approval, running, error
    }

    public var state: State
    /// Link para entrar na conta, quando `state` é `.login`.
    public var authURL: String?
    /// Endereço deste Mac na rede privada (100.x).
    public var address: String?
    /// Nome da conta. Precisa ser a mesma no outro computador.
    public var network: String?
    public var error: String?

    public init(state: State, authURL: String? = nil, address: String? = nil, network: String? = nil, error: String? = nil) {
        self.state = state
        self.authURL = authURL
        self.address = address
        self.network = network
        self.error = error
    }

    public static let off = RemoteAccessStatus(state: .off)

    /// Lê uma linha do auxiliar. nil quando não é uma situação (qualquer outra coisa é ignorada).
    public static func parse(_ line: String) -> RemoteAccessStatus? {
        try? JSONDecoder().decode(RemoteAccessStatus.self, from: Data(line.utf8))
    }

    /// Só abre no navegador um link http(s).
    public var loginURL: URL? {
        guard state == .login, let authURL, let url = URL(string: authURL),
              ["https", "http"].contains(url.scheme ?? "") else { return nil }
        return url
    }
}

/// Acesso aos projetos liberados de fora da rede local, pelo motor do Tailscale embutido no CodeLab.
///
/// O auxiliar `codelab-remote` (Go, connect/cmd/codelab-remote) vai dentro do app. Ele entra na rede privada
/// da conta e repassa só três portas para o 127.0.0.1 deste Mac: a do pareamento e as duas do Apache que já
/// servem a rede local. Nada abre no roteador, e projetos não liberados continuam fechados.
public final class RemoteAccess: @unchecked Sendable {
    public struct Configuration: Equatable, Sendable {
        public var helper: URL
        public var directory: URL
        public var name: String
        /// Servidor de coordenação próprio (Headscale). nil = Tailscale.
        public var controlURL: String?
        /// Porta na rede privada → porta em 127.0.0.1.
        public var forwards: [Int: Int]

        public init(helper: URL, directory: URL, name: String, controlURL: String?, forwards: [Int: Int]) {
            self.helper = helper
            self.directory = directory
            self.name = name
            self.controlURL = controlURL
            self.forwards = forwards
        }

        public var arguments: [String] {
            var list = ["--dir", directory.path, "--name", name]
            if let controlURL { list += ["--control-url", controlURL] }
            for (port, target) in forwards.sorted(by: { $0.key < $1.key }) { list += ["--forward", "\(port)=\(target)"] }
            return list
        }
    }

    /// Chamado a cada mudança, fora da thread principal.
    public var onChange: (@Sendable (RemoteAccessStatus) -> Void)?

    private let queue = DispatchQueue(label: "dev.codelab.remote-access")
    private let restartDelay: TimeInterval
    // Tudo abaixo só é tocado na fila.
    private var wanted: Configuration?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()

    public init(restartDelay: TimeInterval = 10) {
        self.restartDelay = restartDelay
    }

    /// Liga com esta configuração (ou desliga, com nil). Repetir a mesma não faz nada.
    public func update(_ configuration: Configuration?) {
        queue.async {
            guard self.wanted != configuration else { return }
            self.wanted = configuration
            self.stopProcess()
            if configuration == nil { self.onChange?(.off) } else { self.launch() }
        }
    }

    /// Tira este Mac da conta e apaga a identidade guardada. Se continuar ligado, volta pedindo para entrar.
    public func logout() {
        queue.async {
            guard self.process != nil else { return }
            self.onChange?(RemoteAccessStatus(state: .starting))
            try? self.input?.write(contentsOf: Data("logout\n".utf8))
        }
    }

    /// Servidor de coordenação digitado nos Ajustes: vazio é o Tailscale (nil); inválido também devolve nil em `valid`.
    public static func normalizedControlURL(_ raw: String) -> (valid: Bool, value: String?) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        if text.isEmpty { return (true, nil) }
        guard let parts = URLComponents(string: text), ["https", "http"].contains(parts.scheme ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil else { return (false, nil) }
        return (true, text)
    }

    private func launch() {
        guard let configuration = wanted, process == nil else { return }
        guard FileManager.default.isExecutableFile(atPath: configuration.helper.path) else {
            onChange?(RemoteAccessStatus(state: .error, error: "Falta o componente do acesso remoto nesta cópia do CodeLab. Instale a versão mais nova."))
            return
        }
        let process = Process()
        process.executableURL = configuration.helper
        process.arguments = configuration.arguments
        let output = Pipe(), input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        buffer = Data()
        output.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            guard let self, let process else { return }
            self.queue.async {
                if self.process === process { self.receive(data) }
            }
        }
        process.terminationHandler = { [weak self] ended in
            guard let self else { return }
            self.queue.async { self.ended(ended) }
        }
        do {
            try process.run()
            self.process = process
            self.input = input.fileHandleForWriting
            onChange?(RemoteAccessStatus(state: .starting))
        } catch {
            onChange?(RemoteAccessStatus(state: .error, error: "Não deu para abrir o acesso remoto: \(error.localizedDescription)"))
            scheduleRestart()
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
            buffer = Data(buffer[buffer.index(after: newline)...])
            if let status = RemoteAccessStatus.parse(line) { onChange?(status) }
        }
    }

    /// O auxiliar terminou sem ninguém pedir: depois de sair da conta volta já; se foi um erro, espera um pouco.
    private func ended(_ ended: Process) {
        guard process === ended else { return }
        process = nil
        input = nil
        if ended.terminationStatus == 0 { launch() } else { scheduleRestart() }
    }

    private func scheduleRestart() {
        queue.asyncAfter(deadline: .now() + restartDelay) { self.launch() }
    }

    private func stopProcess() {
        guard let running = process else { return }
        process = nil
        try? input?.close() // o auxiliar termina quando a entrada fecha
        input = nil
        queue.asyncAfter(deadline: .now() + 5) { if running.isRunning { running.terminate() } }
    }
}
