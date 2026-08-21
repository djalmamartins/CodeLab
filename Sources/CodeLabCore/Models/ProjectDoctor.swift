import Foundation

public enum DoctorCheckStatus: String, Codable, Sendable {
    case passed
    case warning
    case failed
}

public struct DoctorCheck: Identifiable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let status: DoctorCheckStatus
    public let detail: String

    public init(id: UUID = UUID(), name: String, status: DoctorCheckStatus, detail: String) {
        self.id = id
        self.name = name
        self.status = status
        self.detail = detail
    }
}

public struct ProjectDoctorReport: Codable, Sendable {
    public let project: LocalProject
    public let generatedAt: Date
    public let checks: [DoctorCheck]

    public var passedCount: Int { checks.filter { $0.status == .passed }.count }
    public var issueCount: Int { checks.filter { $0.status != .passed }.count }

    public init(project: LocalProject, generatedAt: Date = Date(), checks: [DoctorCheck]) {
        self.project = project
        self.generatedAt = generatedAt
        self.checks = checks
    }
}
