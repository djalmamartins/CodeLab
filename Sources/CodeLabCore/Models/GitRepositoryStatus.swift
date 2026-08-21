import Foundation

public struct GitRepositoryStatus: Identifiable, Sendable {
    public var id: String { projectPath }
    public let projectPath: String
    public let branch: String
    public let remote: String?
    public let changedFiles: [String]
    public let ahead: Int
    public let behind: Int
    public let lastCommit: String?
    public let isRepository: Bool

    public init(
        projectPath: String,
        branch: String,
        remote: String?,
        changedFiles: [String],
        ahead: Int,
        behind: Int,
        lastCommit: String?,
        isRepository: Bool
    ) {
        self.projectPath = projectPath
        self.branch = branch
        self.remote = remote
        self.changedFiles = changedFiles
        self.ahead = ahead
        self.behind = behind
        self.lastCommit = lastCommit
        self.isRepository = isRepository
    }
}
