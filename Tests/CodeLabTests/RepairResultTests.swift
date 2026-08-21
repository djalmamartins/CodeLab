import XCTest
@testable import CodeLabCore

final class RepairResultTests: XCTestCase {
    func testRepairResultCountsSucceededAndFailedActions() {
        let project = LocalProject.defaults(name: "organic", basePath: "/tmp")
        let result = ProjectRepairResult(
            project: project,
            actions: [
                .init(name: "Permissions", detail: "Fixed", succeeded: true),
                .init(name: "DNS", detail: "Still unavailable", succeeded: false),
                .init(name: "Apache", detail: "Fixed", succeeded: true)
            ]
        )

        XCTAssertEqual(result.succeededCount, 2)
        XCTAssertEqual(result.failedCount, 1)
    }
}
