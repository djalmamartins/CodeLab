import XCTest
@testable import CodeLabCore

final class ProjectDiscoveryTests: XCTestCase {
    func testResolvedDocumentRootPrefersExistingPublicIndex() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeLabDiscovery-\(UUID().uuidString)")
        let publicDir = root.appendingPathComponent("public")
        try FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
        try "<?php echo 'ok';".write(
            to: publicDir.appendingPathComponent("index.php"),
            atomically: true,
            encoding: .utf8
        )
        defer { try? FileManager.default.removeItem(at: root) }

        XCTAssertEqual(
            ProjectDiscovery.resolvedDocumentRoot(projectRoot: root, preferred: "."),
            "public"
        )
    }

    func testResolvedDocumentRootFallsBackToProjectRootIndex() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeLabDiscovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "<h1>ok</h1>".write(
            to: root.appendingPathComponent("index.html"),
            atomically: true,
            encoding: .utf8
        )
        defer { try? FileManager.default.removeItem(at: root) }

        XCTAssertEqual(
            ProjectDiscovery.resolvedDocumentRoot(projectRoot: root, preferred: nil),
            "."
        )
    }
}
