import XCTest
@testable import CodeLabCore

final class DomainUpdateTests: XCTestCase {
    func testSubdomainHostsUseProjectDomain() {
        var project = LocalProject.defaults(
            name: "organic",
            basePath: "/tmp"
        )
        project.subdomains = ["api", "admin"]

        XCTAssertEqual(
            project.subdomainHosts,
            ["api.organic.lab", "admin.organic.lab"]
        )
    }

    func testNormalizedSubdomainsRemoveWWWAndDuplicates() {
        let values = LocalProject.normalizedSubdomains(
            ["api", "API", "www", "admin", "api.organic.lab"]
        )

        XCTAssertTrue(values.contains("api"))
        XCTAssertTrue(values.contains("admin"))
        XCTAssertFalse(values.contains("www"))
        XCTAssertEqual(
            values.filter { $0 == "api" }.count,
            1
        )
    }
}
