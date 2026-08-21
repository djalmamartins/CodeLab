import XCTest
@testable import CodeLabCore

final class BackupManagerTests: XCTestCase {
    func testBackupSnapshotCodable() throws {
        let snapshot = BackupSnapshot(
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            reason: "Before test",
            projectName: "organic",
            directoryPath: "/tmp/backup",
            files: ["xampp/etc/httpd.conf", "project/.codelab.json"]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(BackupSnapshot.self, from: data)

        XCTAssertEqual(decoded.reason, snapshot.reason)
        XCTAssertEqual(decoded.projectName, "organic")
        XCTAssertEqual(decoded.files.count, 2)
    }

    func testSnapshotWithoutProjectRepresentsSystemBackup() {
        let snapshot = BackupSnapshot(
            reason: "Manual backup",
            projectName: nil,
            directoryPath: "/tmp/system",
            files: []
        )

        XCTAssertNil(snapshot.projectName)
        XCTAssertEqual(snapshot.reason, "Manual backup")
    }
}
