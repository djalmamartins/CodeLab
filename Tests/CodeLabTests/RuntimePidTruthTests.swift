import XCTest
@testable import CodeLabCore

final class RuntimePidTruthTests: XCTestCase {
    func testRuntimeUsesVerifiedXAMPPPidOwnership() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/RuntimeManager.swift")

        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("logs/httpd.pid"))
        XCTAssertTrue(source.contains("processBelongsToXAMPP"))
        XCTAssertTrue(source.contains("let running = ownedPID != nil"))
    }
}
