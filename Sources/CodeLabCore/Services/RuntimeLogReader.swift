import Foundation

public struct RuntimeLogSnapshot: Sendable {
    public let apache: String
    public let mariaDB: String

    public init(apache: String, mariaDB: String) {
        self.apache = apache
        self.mariaDB = mariaDB
    }
}

public actor RuntimeLogReader {
    public init() {}

    public func read(xamppRoot: String?, maxLines: Int = 150) -> RuntimeLogSnapshot {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            return RuntimeLogSnapshot(apache: "XAMPP not detected.", mariaDB: "XAMPP not detected.")
        }

        let apacheCandidates = [
            "\(root)/logs/error_log",
            "\(root)/apache2/logs/error_log"
        ]
        let apache = tail(apacheCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }), lines: maxLines)

        let mysqlRoot = URL(fileURLWithPath: "\(root)/var/mysql")
        let errFiles = (try? FileManager.default.contentsOfDirectory(
            at: mysqlRoot,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ))?.filter { $0.pathExtension == "err" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }

        let maria = tail(errFiles?.first?.path, lines: maxLines)
        return RuntimeLogSnapshot(
            apache: apache.isEmpty ? "No Apache error log found." : apache,
            mariaDB: maria.isEmpty ? "No MariaDB error log found." : maria
        )
    }

    private func tail(_ path: String?, lines: Int) -> String {
        guard let path, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return "" }
        return text.split(separator: "\n", omittingEmptySubsequences: false).suffix(lines).joined(separator: "\n")
    }
}
