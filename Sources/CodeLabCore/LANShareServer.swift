#if canImport(Network)
import Foundation
import Network

/// Escuta na rede local e se anuncia por Bonjour como `_codelab._tcp`.
/// Cada conexão traz um pedido; a resposta vem do LANShareHandler e a conexão fecha.
public final class LANShareServer: @unchecked Sendable {
    public let port: Int
    public let handler: LANShareHandler
    private let queue = DispatchQueue(label: "dev.codelab.lan-share")
    private var listener: NWListener?

    /// Estado para a tela: escutando, ou o erro (por exemplo, porta em uso).
    public var onStateChange: (@Sendable (String?) -> Void)?

    public init(port: Int, handler: LANShareHandler) {
        self.port = port
        self.handler = handler
    }

    public func start() throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            throw CodeLabError.commandFailed("Porta inválida para o compartilhamento: \(port)")
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: nwPort)
        listener.service = NWListener.Service(name: handler.serverName, type: LANShare.bonjourType)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(let error): self?.onStateChange?("O compartilhamento parou: \(error.localizedDescription)")
            case .ready: self?.onStateChange?(nil)
            default: break
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        // Conexão que não manda nada em 10 s é fechada.
        queue.asyncAfter(deadline: .now() + 10) { [weak connection] in
            if let connection, connection.state != .cancelled { connection.cancel() }
        }
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .complete(let request):
                let address = Self.remoteAddress(of: connection)
                let handler = self.handler
                Task {
                    let response = await handler.respond(to: request, from: address)
                    connection.send(content: response.serialized, completion: .contentProcessed { _ in connection.cancel() })
                }
            case .invalid:
                connection.send(content: HTTPResponse.error(400, "Pedido inválido.").serialized,
                                completion: .contentProcessed { _ in connection.cancel() })
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private static func remoteAddress(of connection: NWConnection) -> String? {
        if case .hostPort(let host, _) = connection.endpoint {
            switch host {
            case .ipv4(let address): return "\(address)"
            case .ipv6(let address): return "\(address)"
            case .name(let name, _): return name
            @unknown default: return nil
            }
        }
        return nil
    }
}
#endif
