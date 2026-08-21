import XCTest
@testable import CodeLabCore

final class RuntimeCommandTests: XCTestCase {
    func testProjectEngineAvoidsGeneralXAMPPStartStopCommands() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/ProjectEngine.swift")

        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertFalse(source.contains("\\(shellQuote(xampp)) stop\n"))
        XCTAssertFalse(source.contains("\\(shellQuote(xampp)) start\n"))
        XCTAssertFalse(source.contains("\\(shellQuote(xampp)) restart\n"))
    }
}
