import XCTest
@testable import CodeLabCore

final class RuntimeCommandTests: XCTestCase {
    private func runtimeSource() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CodeLabCore/Services/RuntimeManager.swift")

        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    func testRuntimeManagerUsesVerifiedXAMPPPidForGracefulStop() throws {
        let source = try runtimeSource()

        XCTAssertTrue(source.contains("servicePID"))
        XCTAssertTrue(source.contains("processBelongsToXAMPP"))
        XCTAssertTrue(source.contains("/bin/kill -TERM"))
        XCTAssertTrue(source.contains("logs/httpd.pid"))
        XCTAssertFalse(source.contains("killall"))
        XCTAssertFalse(source.contains("pkill"))
    }

    func testRuntimeManagerSeparatesXAMPPOwnershipFromPortDiagnostics() throws {
        let source = try runtimeSource()

        XCTAssertTrue(source.contains("inspectPort"))
        XCTAssertTrue(source.contains("belongsToXAMPP"))
        XCTAssertTrue(source.contains("port conflict"))
        XCTAssertTrue(source.contains("xamppPorts"))
    }

    func testRuntimeManagerUsesXAMPPServiceScopedWrapper() throws {
        let source = try runtimeSource()

        XCTAssertTrue(source.contains("runXAMPPWrapper"))
        XCTAssertTrue(source.contains(#"\(action)\(suffix)"#))
        XCTAssertTrue(source.contains("case .apache: suffix = \"apache\""))
        XCTAssertTrue(source.contains("case .mariaDB: suffix = \"mysql\""))
        XCTAssertFalse(source.contains("killall httpd"))
        XCTAssertFalse(source.contains("pkill"))
    }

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
