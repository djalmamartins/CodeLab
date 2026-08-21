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

public struct RuntimePortOwner: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(port)-\(pid ?? -1)-\(processName ?? "unknown")" }

    public let port: Int
    public let listening: Bool
    public let pid: Int?
    public let processName: String?
    public let command: String?
    public let belongsToXAMPP: Bool

    public init(
        port: Int,
        listening: Bool,
        pid: Int?,
        processName: String?,
        command: String?,
        belongsToXAMPP: Bool
    ) {
        self.port = port
        self.listening = listening
        self.pid = pid
        self.processName = processName
        self.command = command
        self.belongsToXAMPP = belongsToXAMPP
    }
}

public struct RuntimeServiceStatus: Identifiable, Codable, Sendable {
    public var id: RuntimeService { service }

    public let service: RuntimeService
    public let running: Bool
    public let pid: Int?
    public let ports: [Int]
    public let detail: String

    /// True when XAMPP's own ctl.sh reports the service as running.
    public let controllerRunning: Bool

    /// Every known default-port listener, including competing Homebrew/system processes.
    public let portOwners: [RuntimePortOwner]

    public init(
        service: RuntimeService,
        running: Bool,
        pid: Int?,
        ports: [Int],
        detail: String,
        controllerRunning: Bool = false,
        portOwners: [RuntimePortOwner] = []
    ) {
        self.service = service
        self.running = running
        self.pid = pid
        self.ports = ports
        self.detail = detail
        self.controllerRunning = controllerRunning
        self.portOwners = portOwners
    }

    public var conflictingPorts: [RuntimePortOwner] {
        portOwners.filter { $0.listening && !$0.belongsToXAMPP }
    }

    public var hasConflict: Bool {
        !conflictingPorts.isEmpty
    }
}
