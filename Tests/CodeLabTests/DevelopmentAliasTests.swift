import XCTest
@testable import CodeLabCore

final class DevelopmentAliasTests: XCTestCase {
    func testProjectEngineKeepsDevelopmentAliasesRestricted() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/ProjectEngine.swift")

        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("developmentAliasBlock"))
        XCTAssertTrue(source.contains("guard project.documentRoot != \".\" else { return \"\" }"))
        XCTAssertTrue(source.contains("Options Indexes FollowSymLinks"))
        XCTAssertTrue(source.contains("\"vendor\""))
        XCTAssertTrue(source.contains("\"storage\""))
        XCTAssertTrue(source.contains("\"node_modules\""))
        XCTAssertTrue(source.contains("!name.hasPrefix(\".\")"))
    }
}
