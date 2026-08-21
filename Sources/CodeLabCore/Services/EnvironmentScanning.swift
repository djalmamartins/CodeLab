import Foundation

public protocol EnvironmentScanning: Sendable {
    func scan() async -> EnvironmentReport
}
