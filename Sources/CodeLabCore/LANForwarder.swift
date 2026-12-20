#if canImport(Network)
import Foundation
import Network

/// Recebe as conexões da rede local nos IPs do Mac (47880/47843) e repassa, byte a byte, para o Apache
/// em 127.0.0.1:47980/47943. O TLS passa intacto (o certificado é o do Apache).
///
/// Por que não o Docker: o Docker Desktop não publica portas num IP específico da rede do Mac; ele troca
/// por 127.0.0.1 com uma porta aleatória que às vezes colide ("address already in use") e derruba o Apache.
/// Assim a rede local também só funciona com o CodeLab aberto.
public final class LANForwarder: @unchecked Sendable {
    public struct Route: Hashable, Sendable {
        public var address: String
        public var port: Int
        public var target: Int
    }

    private let queue = DispatchQueue(label: "dev.codelab.lan-forwarder")
    private var listeners: [Route: NWListener] = [:]
    private var problems: [Route: String] = [:]

    /// Chamado quando uma porta não abre ou volta a abrir: a mensagem, ou nil quando está tudo certo.
    public var onProblem: (@Sendable (String?) -> Void)?

    public init() {}

    public static func routes(for binding: ProjectContainers.LANBinding) -> [Route] {
        binding.addresses.flatMap { address in
            [Route(address: address, port: binding.httpPort, target: binding.internalHTTPPort),
             Route(address: address, port: binding.httpsPort, target: binding.internalHTTPSPort)]
        }
    }

    /// Abre o que falta e fecha o que saiu (IP mudou, compartilhamento desligado).
    public func update(_ routes: [Route]) {
        queue.async { self.apply(Set(routes)) }
    }

    public func stop() { update([]) }

    private func apply(_ wanted: Set<Route>) {
        for (route, listener) in listeners where !wanted.contains(route) {
            listener.cancel()
            listeners[route] = nil
            problems[route] = nil
        }
        for route in wanted where listeners[route] == nil {
            open(route)
        }
        report()
    }

    private func open(_ route: Route) {
        guard let ip = IPv4Address(route.address), let port = NWEndpoint.Port(rawValue: UInt16(clamping: route.port)) else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(ip), port: port)
        do {
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in self?.forward(connection, to: route.target) }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .failed(let error):
                    self.problems[route] = "Não deu para abrir \(route.address):\(route.port): \(error.localizedDescription)"
                    self.listeners[route]?.cancel()
                    self.listeners[route] = nil
                    self.report()
                case .ready:
                    self.problems[route] = nil
                    self.report()
                default: break
                }
            }
            listener.start(queue: queue)
            listeners[route] = listener
        } catch {
            problems[route] = "Não deu para abrir \(route.address):\(route.port): \(error.localizedDescription)"
        }
    }

    private func report() {
        let text = problems.values.sorted().first
        onProblem?(text)
    }

    private func forward(_ client: NWConnection, to target: Int) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: target)) else { client.cancel(); return }
        let upstream = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
        let session = Session(client: client, upstream: upstream)
        for connection in [client, upstream] {
            connection.stateUpdateHandler = { state in
                switch state {
                case .failed, .cancelled: session.close()
                default: break
                }
            }
            connection.start(queue: queue)
        }
        pipe(from: client, to: upstream, session: session)
        pipe(from: upstream, to: client, session: session)
    }

    /// As duas pontas de uma conexão repassada. Fecha tudo quando os dois sentidos terminam ou dá erro.
    private final class Session: @unchecked Sendable {
        let client: NWConnection
        let upstream: NWConnection
        private var finished = 0
        private var closed = false

        init(client: NWConnection, upstream: NWConnection) {
            self.client = client
            self.upstream = upstream
        }

        // Tudo roda na mesma fila do LANForwarder, então não precisa de trava.
        func finishOneDirection() {
            finished += 1
            if finished >= 2 { close() }
        }

        func close() {
            guard !closed else { return }
            closed = true
            client.cancel()
            upstream.cancel()
        }
    }

    /// Copia de um lado para o outro até ele fechar; então avisa o outro lado (meia-conexão).
    private func pipe(from source: NWConnection, to destination: NWConnection, session: Session) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            let ended = isComplete || error != nil
            let next = {
                if error != nil {
                    session.close()
                } else if ended {
                    destination.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                    session.finishOneDirection()
                } else {
                    self?.pipe(from: source, to: destination, session: session)
                }
            }
            if let data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { sendError in
                    if sendError != nil { session.close() } else { next() }
                })
            } else {
                next()
            }
        }
    }
}
#endif
