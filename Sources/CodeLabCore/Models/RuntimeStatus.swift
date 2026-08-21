import Foundation

public enum RuntimeService: String, CaseIterable, Identifiable, Codable, Sendable {
    case apache = "Apache"
    case mariaDB = "MariaDB"

    public var id: String { rawValue }

    public var defaultPorts: [Int] {
        switch self {
        case .apache: [80, 443]
        case .mariaDB: [3306]
        }
    }
}

public struct RuntimeServiceStatus: Identifiable, Codable, Sendable {
    public var id: RuntimeService { service }
    public let service: RuntimeService
    public let running: Bool
    public let pid: Int?
    public let ports: [Int]
    public let detail: String

    public init(service: RuntimeService, running: Bool, pid: Int?, ports: [Int], detail: String) {
        self.service = service
        self.running = running
        self.pid = pid
        self.ports = ports
        self.detail = detail
    }
}
