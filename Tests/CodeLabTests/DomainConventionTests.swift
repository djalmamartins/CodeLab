import XCTest
@testable import CodeLabCore

final class DomainConventionTests: XCTestCase {
    func testWWWIsCanonicalAndSubdomainsAreNormalized() {
        var project = LocalProject.defaults(name: "organic", basePath: "/tmp")
        project.subdomains = LocalProject.normalizedSubdomains(["API", "docs", "www", "bad label", "api"])

        XCTAssertEqual(project.primaryDomain, "www.organic.lab")
        XCTAssertEqual(project.primaryURL, "https://www.organic.lab")
        XCTAssertEqual(project.subdomains, ["api", "docs"])
        XCTAssertEqual(project.subdomainHosts, ["api.organic.lab", "docs.organic.lab"])
    }
}
