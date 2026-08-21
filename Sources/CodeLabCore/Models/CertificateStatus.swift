import Foundation

public struct CertificateEnvironmentStatus: Sendable {
    public let mkcertInstalled: Bool
    public let caRoot: String?
    public let rootCAExists: Bool

    public init(mkcertInstalled: Bool, caRoot: String?, rootCAExists: Bool) {
        self.mkcertInstalled = mkcertInstalled
        self.caRoot = caRoot
        self.rootCAExists = rootCAExists
    }
}

public struct ProjectCertificateStatus: Identifiable, Sendable {
    public var id: String { projectName }
    public let projectName: String
    public let domain: String
    public let certificatePath: String
    public let keyPath: String
    public let certificateExists: Bool
    public let keyExists: Bool

    public init(projectName: String, domain: String, certificatePath: String, keyPath: String, certificateExists: Bool, keyExists: Bool) {
        self.projectName = projectName
        self.domain = domain
        self.certificatePath = certificatePath
        self.keyPath = keyPath
        self.certificateExists = certificateExists
        self.keyExists = keyExists
    }
}
