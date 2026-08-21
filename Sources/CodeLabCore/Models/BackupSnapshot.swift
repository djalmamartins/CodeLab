import Foundation

public struct BackupSnapshot: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let reason: String
    public let projectName: String?
    public let directoryPath: String
    public let files: [String]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        reason: String,
        projectName: String?,
        directoryPath: String,
        files: [String]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.reason = reason
        self.projectName = projectName
        self.directoryPath = directoryPath
        self.files = files
    }
}
