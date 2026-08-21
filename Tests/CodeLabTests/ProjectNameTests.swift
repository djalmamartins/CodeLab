import XCTest
@testable import CodeLabCore

final class ProjectNameTests: XCTestCase {
    func testNormalization() {
        XCTAssertEqual(ProjectName.normalized(" Organic Site "), "organic-site")
    }

    func testDefaultProjectDatabase() {
        let project = LocalProject.defaults(name: "organic", basePath: "/tmp")
        XCTAssertEqual(project.domain, "organic.lab")
        XCTAssertEqual(project.primaryDomain, "www.organic.lab")
        XCTAssertEqual(project.primaryURL, "https://www.organic.lab")
        XCTAssertEqual(project.databaseName, "organic_db")
        XCTAssertEqual(project.rootPath, "/tmp/organic")
    }
}
