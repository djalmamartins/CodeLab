import Foundation

public struct NetworkStatus: Sendable {
    public let interfaceName: String?
    public let localIPv4: String?
    public let firewallEnabled: Bool?
    public let wifiLikeNetwork: Bool

    public init(
        interfaceName: String?,
        localIPv4: String?,
        firewallEnabled: Bool?,
        wifiLikeNetwork: Bool
    ) {
        self.interfaceName = interfaceName
        self.localIPv4 = localIPv4
        self.firewallEnabled = firewallEnabled
        self.wifiLikeNetwork = wifiLikeNetwork
    }

    public var available: Bool { localIPv4 != nil }
}
