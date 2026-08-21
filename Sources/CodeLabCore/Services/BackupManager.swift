import Foundation

public enum BackupManagerError: LocalizedError, Sendable {
    case xamppNotFound
    case snapshotNotFound
    case invalidSnapshot(String)
    case fileOperation(String)

    public var errorDescription: String? {
        switch self {
        case .xamppNotFound:
            return "XAMPP was not found."
        case .snapshotNotFound:
            return "Backup snapshot was not found."
        case .invalidSnapshot(let value):
            return "Invalid backup snapshot: \(value)"
        case .fileOperation(let value):
            return value
        }
    }
}

public final class BackupManager: @unchecked Sendable {
    private let fm = FileManager.default

    public init() {}

    public func snapshots() throws -> [BackupSnapshot] {
        let root = try backupRoot()
        guard fm.fileExists(atPath: root.path) else { return [] }

        let directories = try fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        return directories.compactMap { directory in
            let manifest = directory.appendingPathComponent("snapshot.json")
            guard let data = try? Data(contentsOf: manifest) else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(BackupSnapshot.self, from: data)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    public func createSnapshot(
        reason: String,
        project: LocalProject? = nil,
        xamppRoot: String?
    ) throws -> BackupSnapshot {
        guard let xampp = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw BackupManagerError.xamppNotFound
        }

        let root = try backupRoot()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let id = UUID()
        let stamp = Self.timestamp.string(from: Date())
        let projectPart = project?.name ?? "system"
        let directory = root.appendingPathComponent(
            "\(stamp)-\(projectPart)-\(id.uuidString.prefix(8))",
            isDirectory: true
        )
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        var captured: [String] = []

        // Apache files are the highest-risk mutable system configuration.
        let apacheCandidates = [
            "\(xampp)/etc/httpd.conf",
            "\(xampp)/etc/extra/httpd-vhosts.conf",
            "\(xampp)/etc/extra/codelab-vhosts.conf"
        ]

        for source in apacheCandidates where fm.fileExists(atPath: source) {
            let relative = "xampp/" + source.replacingOccurrences(of: xampp + "/", with: "")
            try copy(source: source, relativePath: relative, into: directory)
            captured.append(relative)
        }

        // dnsmasq is only captured when it exists and is readable. CodeLab never
        // escalates privileges just to take a snapshot.
        for source in ["/opt/homebrew/etc/dnsmasq.conf", "/usr/local/etc/dnsmasq.conf"] {
            if fm.isReadableFile(atPath: source) {
                let relative = "system" + source
                try copy(source: source, relativePath: relative, into: directory)
                captured.append(relative)
            }
        }

        if let project {
            let metadata = "\(project.rootPath)/.codelab.json"
            if fm.fileExists(atPath: metadata) {
                let relative = "project/.codelab.json"
                try copy(source: metadata, relativePath: relative, into: directory)
                captured.append(relative)
            }

            let webRoot = project.documentRoot == "."
                ? project.rootPath
                : "\(project.rootPath)/\(project.documentRoot)"
            let htaccess = "\(webRoot)/.htaccess"
            if fm.fileExists(atPath: htaccess) {
                let relative = "project/.htaccess"
                try copy(source: htaccess, relativePath: relative, into: directory)
                captured.append(relative)
            }

            let certDirectory = fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)", isDirectory: true)

            if fm.fileExists(atPath: certDirectory.path) {
                let target = directory.appendingPathComponent("certificates", isDirectory: true)
                try fm.copyItem(at: certDirectory, to: target)
                captured.append("certificates/")
            }
        }

        let snapshot = BackupSnapshot(
            id: id,
            reason: reason,
            projectName: project?.name,
            directoryPath: directory.path,
            files: captured
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: directory.appendingPathComponent("snapshot.json"), options: .atomic)

        return snapshot
    }

    public func restore(
        _ snapshot: BackupSnapshot,
        project: LocalProject?,
        xamppRoot: String?
    ) throws {
        guard let xampp = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw BackupManagerError.xamppNotFound
        }

        let directory = URL(fileURLWithPath: snapshot.directoryPath, isDirectory: true)
        guard fm.fileExists(atPath: directory.path) else {
            throw BackupManagerError.snapshotNotFound
        }

        // Create a safety snapshot immediately before a restore. A failed or
        // unwanted restore can therefore itself be rolled back.
        _ = try createSnapshot(
            reason: "Before restoring \(snapshot.id.uuidString)",
            project: project,
            xamppRoot: xampp
        )

        for relative in snapshot.files {
            if relative.hasPrefix("xampp/") {
                let source = directory.appendingPathComponent(relative)
                let targetRelative = String(relative.dropFirst("xampp/".count))
                let target = URL(fileURLWithPath: xampp).appendingPathComponent(targetRelative)
                try restoreFile(source: source, target: target)
            } else if relative == "project/.codelab.json", let project {
                let source = directory.appendingPathComponent(relative)
                let target = URL(fileURLWithPath: project.rootPath).appendingPathComponent(".codelab.json")
                try restoreFile(source: source, target: target)
            } else if relative == "project/.htaccess", let project {
                let source = directory.appendingPathComponent(relative)
                let webRoot = project.documentRoot == "."
                    ? project.rootPath
                    : "\(project.rootPath)/\(project.documentRoot)"
                let target = URL(fileURLWithPath: webRoot).appendingPathComponent(".htaccess")
                try restoreFile(source: source, target: target)
            } else if relative == "certificates/", let project {
                let source = directory.appendingPathComponent("certificates", isDirectory: true)
                let target = fm.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)", isDirectory: true)

                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: target)
            }
        }
    }

    public func delete(_ snapshot: BackupSnapshot) throws {
        let directory = URL(fileURLWithPath: snapshot.directoryPath, isDirectory: true)
        guard fm.fileExists(atPath: directory.path) else {
            throw BackupManagerError.snapshotNotFound
        }
        try fm.removeItem(at: directory)
    }

    public func prune(keepingLatest count: Int = 30) throws {
        let values = try snapshots()
        guard values.count > count else { return }
        for snapshot in values.dropFirst(count) {
            try? fm.removeItem(atPath: snapshot.directoryPath)
        }
    }

    private func backupRoot() throws -> URL {
        let root = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Backups", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func copy(source: String, relativePath: String, into directory: URL) throws {
        let target = directory.appendingPathComponent(relativePath)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        if fm.fileExists(atPath: target.path) {
            try fm.removeItem(at: target)
        }

        do {
            try fm.copyItem(atPath: source, toPath: target.path)
        } catch {
            throw BackupManagerError.fileOperation(
                "Could not back up \(source): \(error.localizedDescription)"
            )
        }
    }

    private func restoreFile(source: URL, target: URL) throws {
        guard fm.fileExists(atPath: source.path) else {
            throw BackupManagerError.invalidSnapshot(source.lastPathComponent)
        }

        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        do {
            if fm.fileExists(atPath: target.path) {
                try fm.removeItem(at: target)
            }
            try fm.copyItem(at: source, to: target)
        } catch {
            throw BackupManagerError.fileOperation(
                "Could not restore \(target.path): \(error.localizedDescription)"
            )
        }
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
