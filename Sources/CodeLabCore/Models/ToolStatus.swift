import Foundation

public enum AvailabilityStatus: String, Codable, Sendable {
    case available
    case missing
    case unknown
}

public struct ToolStatus: Identifiable, Codable, Sendable {
    public let id: String
    public let name: String
    public let status: AvailabilityStatus
    public let path: String?
    public let version: String?
    public let note: String?

    public init(name: String, status: AvailabilityStatus, path: String? = nil, version: String? = nil, note: String? = nil) {
        self.id = name.lowercased()
        self.name = name
        self.status = status
        self.path = path
        self.version = version
        self.note = note
    }
}

public struct EnvironmentReport: Sendable {
    public let generatedAt: Date
    public let xamppRoot: String?
    public let tools: [ToolStatus]

    public init(generatedAt: Date, xamppRoot: String?, tools: [ToolStatus]) {
        self.generatedAt = generatedAt
        self.xamppRoot = xamppRoot
        self.tools = tools
    }

    public static let empty = EnvironmentReport(generatedAt: .distantPast, xamppRoot: nil, tools: [])
}
