import Foundation

public struct RepairActionResult: Identifiable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let detail: String
    public let succeeded: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        detail: String,
        succeeded: Bool
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.succeeded = succeeded
    }
}

public struct ProjectRepairResult: Codable, Sendable {
    public let project: LocalProject
    public let actions: [RepairActionResult]

    public init(project: LocalProject, actions: [RepairActionResult]) {
        self.project = project
        self.actions = actions
    }

    public var succeededCount: Int { actions.filter(\.succeeded).count }
    public var failedCount: Int { actions.filter { !$0.succeeded }.count }
}
