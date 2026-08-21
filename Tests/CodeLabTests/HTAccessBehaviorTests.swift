import XCTest
@testable import CodeLabCore

final class HTAccessBehaviorTests: XCTestCase {
    func testProjectEnginePreservesRealFilesAndDirectoriesInHtaccess() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/ProjectEngine.swift")

        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("RewriteCond %{REQUEST_FILENAME} -f [OR]"))
        XCTAssertTrue(source.contains("RewriteCond %{REQUEST_FILENAME} -d"))
        XCTAssertTrue(source.contains("RewriteRule ^ - [L]"))
        XCTAssertTrue(source.contains("Options -MultiViews"))
    }
}
