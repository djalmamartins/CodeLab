import Foundation

public struct DatabaseInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let isSystem: Bool

    public init(name: String, isSystem: Bool) {
        self.name = name
        self.isSystem = isSystem
    }
}
