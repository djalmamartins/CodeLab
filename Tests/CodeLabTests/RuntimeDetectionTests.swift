import XCTest
@testable import CodeLabCore

final class RuntimeDetectionTests: XCTestCase {
    func testRuntimeManagerDoesNotDependOnCtlStatus() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/RuntimeManager.swift")

        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("logs/httpd.pid"))
        XCTAssertTrue(source.contains("mysqladmin"))
        XCTAssertTrue(source.contains("apacheResponds"))
        XCTAssertFalse(source.contains("controllerReportsRunning"))
    }
}
