import XCTest
@testable import CodeLabCore

final class NetworkModeTests: XCTestCase {
    func testNetworkAccessIsDisabledByDefault() {
        let project = LocalProject.defaults(name: "organic", basePath: "/tmp")

        XCTAssertFalse(project.networkEnabled)
        XCTAssertNil(project.networkPort)
    }

    func testNetworkMetadataRoundTrip() throws {
        var project = LocalProject.defaults(name: "organic", basePath: "/tmp")
        project.networkEnabled = true
        project.networkPort = 8081

        let metadata = CodeLabProjectMetadata(project: project)
        let data = try JSONEncoder().encode(metadata)
        let decoded = try JSONDecoder().decode(CodeLabProjectMetadata.self, from: data)

        XCTAssertEqual(decoded.networkEnabled, true)
        XCTAssertEqual(decoded.networkPort, 8081)
    }

    func testOldMetadataCanDecodeWithoutNetworkFields() throws {
        let json = """
        {
          "name":"organic",
          "domain":"organic.lab",
          "database":"organic_db",
          "documentRoot":"public",
          "https":true,
          "git":true,
          "managed":true,
          "version":2,
          "subdomains":[]
        }
        """

        let decoded = try JSONDecoder().decode(
            CodeLabProjectMetadata.self,
            from: Data(json.utf8)
        )

        XCTAssertNil(decoded.networkEnabled)
        XCTAssertNil(decoded.networkPort)
    }
}
