import Foundation

public actor ProjectDoctorService {
    public init() {}

    public func inspect(project: LocalProject, xamppRoot: String?) async -> ProjectDoctorReport {
        let fm = FileManager.default
        var checks: [DoctorCheck] = []

        let rootExists = fm.fileExists(atPath: project.rootPath)
        checks.append(.init(
            name: "Project folder",
            status: rootExists ? .passed : .failed,
            detail: rootExists ? project.rootPath : "Project directory not found."
        ))

        let webRoot = project.documentRoot == "." ? project.rootPath : "\(project.rootPath)/\(project.documentRoot)"
        let entry = ["index.php", "index.html", "index.htm"].first {
            fm.fileExists(atPath: "\(webRoot)/\($0)")
        }
        checks.append(.init(
            name: "Entry point",
            status: entry == nil ? .failed : .passed,
            detail: entry.map { "\(webRoot)/\($0)" } ?? "No index.php/index.html/index.htm in DocumentRoot."
        ))

        let htaccess = fm.fileExists(atPath: "\(webRoot)/.htaccess")
        checks.append(.init(
            name: ".htaccess",
            status: htaccess ? .passed : .warning,
            detail: htaccess ? "Found in DocumentRoot." : "Missing in DocumentRoot."
        ))

        let readable = fm.isReadableFile(atPath: webRoot)
        checks.append(.init(
            name: "Permissions",
            status: readable ? .passed : .failed,
            detail: readable ? "DocumentRoot is readable." : "DocumentRoot is not readable."
        ))

        let git = fm.fileExists(atPath: "\(project.rootPath)/.git")
        checks.append(.init(
            name: "Git",
            status: git ? .passed : .warning,
            detail: git ? "Repository initialized." : "No .git repository."
        ))

        let metadata = fm.fileExists(atPath: "\(project.rootPath)/.codelab.json")
        checks.append(.init(
            name: "CodeLab metadata",
            status: metadata ? .passed : .warning,
            detail: metadata ? ".codelab.json found." : "Project is not fully marked as managed."
        ))

        let certRoot = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)")
        let cert = certRoot.appendingPathComponent("\(project.domain).pem").path
        let key = certRoot.appendingPathComponent("\(project.domain)-key.pem").path
        let certExists = fm.fileExists(atPath: cert) && fm.fileExists(atPath: key)
        checks.append(.init(
            name: "Local certificate",
            status: certExists ? .passed : .failed,
            detail: certExists ? "Certificate and key found." : "CodeLab certificate/key missing."
        ))

        if let xampp = xamppRoot ?? XAMPPDetector.detectRoot() {
            let vhost = "\(xampp)/etc/extra/codelab/\(project.name).conf"
            let exists = fm.fileExists(atPath: vhost)
            checks.append(.init(
                name: "Apache VirtualHost",
                status: exists ? .passed : .failed,
                detail: exists ? vhost : "VirtualHost file missing."
            ))

            let db = databaseExists(name: project.databaseName, xamppRoot: xampp)
            checks.append(.init(
                name: "Database",
                status: db ? .passed : .warning,
                detail: db ? "\(project.databaseName) exists." : "Could not confirm \(project.databaseName)."
            ))
        } else {
            checks.append(.init(name: "Apache VirtualHost", status: .failed, detail: "XAMPP not detected."))
            checks.append(.init(name: "Database", status: .warning, detail: "XAMPP not detected."))
        }

        let dnsOK = commandSucceeds("/usr/bin/dscacheutil", ["-q", "host", "-a", "name", project.primaryDomain], contains: "127.0.0.1")
        checks.append(.init(
            name: "DNS .lab",
            status: dnsOK ? .passed : .failed,
            detail: dnsOK ? "\(project.primaryDomain) resolves locally." : "\(project.primaryDomain) did not resolve to 127.0.0.1."
        ))

        let https = commandSucceeds("/usr/bin/curl", [
            "--silent", "--show-error", "--fail", "--max-time", "5",
            "--resolve", "\(project.primaryDomain):443:127.0.0.1",
            "\(project.primaryURL)/", "--output", "/dev/null"
        ])
        checks.append(.init(
            name: "HTTPS response",
            status: https ? .passed : .failed,
            detail: https ? "Trusted HTTPS request succeeded." : "HTTPS request failed. Check CA, certificate, VirtualHost and Apache."
        ))

        return ProjectDoctorReport(project: project, checks: checks)
    }

    private func databaseExists(name: String, xamppRoot: String) -> Bool {
        let clients = ["\(xamppRoot)/bin/mysql", "\(xamppRoot)/bin/mariadb"]
        guard let client = clients.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return false }
        return commandSucceeds(client, ["-u", "root", "-Nse", "SHOW DATABASES LIKE '\(name.replacingOccurrences(of: "'", with: "''"))';"], contains: name)
    }

    private func commandSucceeds(_ executable: String, _ arguments: [String], contains needle: String? = nil) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else { return false }
        if let needle { return output.localizedCaseInsensitiveContains(needle) }
        return true
    }
}
