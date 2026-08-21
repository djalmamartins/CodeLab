import XCTest
@testable import CodeLabCore

final class MetadataCompatibilityTests: XCTestCase {
    func testVersionThreeMetadataRoundTrip() throws {
        var project = LocalProject.defaults(name: "organic", basePath: "/tmp")
        project.subdomains = ["api", "docs"]
        project.networkEnabled = true
        project.networkPort = 8088

        let metadata = CodeLabProjectMetadata(project: project)
        XCTAssertEqual(metadata.version, 3)

        let data = try JSONEncoder().encode(metadata)
        let decoded = try JSONDecoder().decode(CodeLabProjectMetadata.self, from: data)

        XCTAssertEqual(decoded.subdomains ?? [], ["api", "docs"])
        XCTAssertEqual(decoded.networkEnabled, true)
        XCTAssertEqual(decoded.networkPort, 8088)
    }
}
