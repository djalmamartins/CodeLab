import Foundation

public actor DatabaseManager {
    public init() {}

    public func list(xamppRoot: String?) throws -> [DatabaseInfo] {
        let client = try mysqlClient(xamppRoot: xamppRoot)
        let output = try run(client, ["-u", "root", "-Nse", "SHOW DATABASES;"])
        let system: Set<String> = ["information_schema", "mysql", "performance_schema", "sys", "phpmyadmin", "test"]

        return output
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.isEmpty }
            .map { DatabaseInfo(name: $0, isSystem: system.contains($0.lowercased())) }
            .sorted {
                if $0.isSystem != $1.isSystem { return !$0.isSystem }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    public func create(name: String, xamppRoot: String?) throws {
        let safe = try validated(name)
        let client = try mysqlClient(xamppRoot: xamppRoot)
        _ = try run(client, ["-u", "root", "-e",
            "CREATE DATABASE IF NOT EXISTS `\(safe)` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
        ])
    }

    public func drop(name: String, xamppRoot: String?) throws {
        let safe = try validated(name)
        let forbidden: Set<String> = ["information_schema", "mysql", "performance_schema", "sys", "phpmyadmin"]
        guard !forbidden.contains(safe.lowercased()) else {
            throw ProjectEngineError.commandFailed("CodeLab will not delete a system database.")
        }
        let client = try mysqlClient(xamppRoot: xamppRoot)
        _ = try run(client, ["-u", "root", "-e", "DROP DATABASE IF EXISTS `\(safe)`;"])
    }

    public func export(name: String, destination: String, xamppRoot: String?) throws {
        let safe = try validated(name)
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }
        let candidates = ["\(root)/bin/mysqldump", "/opt/homebrew/bin/mysqldump", "/usr/local/bin/mysqldump"]
        guard let dump = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ProjectEngineError.toolMissing("mysqldump")
        }
        let output = try run(dump, ["-u", "root", "--databases", safe])
        try output.write(toFile: destination, atomically: true, encoding: .utf8)
    }

    public func importSQL(file: String, database: String, xamppRoot: String?) throws {
        let safe = try validated(database)
        let client = try mysqlClient(xamppRoot: xamppRoot)
        let sql = try String(contentsOfFile: file, encoding: .utf8)
        try runWithInput(client, ["-u", "root", safe], input: sql)
    }

    private func mysqlClient(xamppRoot: String?) throws -> String {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }
        let candidates = ["\(root)/bin/mysql", "\(root)/bin/mariadb"]
        guard let client = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ProjectEngineError.toolMissing("XAMPP mysql client")
        }
        return client
    }

    private func validated(_ name: String) throws -> String {
        let pattern = #"^[A-Za-z0-9_]+$"#
        guard name.range(of: pattern, options: .regularExpression) != nil else {
            throw ProjectEngineError.commandFailed("Database names may contain only letters, numbers and underscores.")
        }
        return name
    }

    @discardableResult
    private func run(_ executable: String, _ arguments: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard p.terminationStatus == 0 else {
            throw ProjectEngineError.commandFailed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    private func runWithInput(_ executable: String, _ arguments: [String], input: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let stdin = Pipe()
        let stderr = Pipe()
        p.standardInput = stdin
        p.standardError = stderr
        try p.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try? stdin.fileHandleForWriting.close()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            throw ProjectEngineError.commandFailed(String(data: data, encoding: .utf8) ?? "SQL import failed.")
        }
    }
}
