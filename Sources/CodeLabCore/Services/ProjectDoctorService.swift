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
            name: "Certificate files",
            status: certExists ? .passed : .failed,
            detail: certExists ? "Certificate and key found." : "CodeLab certificate/key missing."
        ))

        let certTrusted = certExists && commandSucceeds(
            "/usr/bin/security",
            [
                "verify-cert",
                "-c", cert,
                "-p", "ssl",
                "-s", project.primaryDomain
            ]
        )
        checks.append(.init(
            name: "Certificate trust",
            status: certTrusted ? .passed : .failed,
            detail: certTrusted
                ? "macOS trusts the certificate for \(project.primaryDomain)."
                : "Certificate exists but is not trusted for \(project.primaryDomain). Repair can reinstall the mkcert CA."
        ))

        if let xampp = xamppRoot ?? XAMPPDetector.detectRoot() {
            let apachectl = "\(xampp)/bin/apachectl"
            let apacheSyntaxOK = commandSucceeds(apachectl, ["-t"])
            checks.append(.init(
                name: "Apache syntax",
                status: apacheSyntaxOK ? .passed : .failed,
                detail: apacheSyntaxOK ? "apachectl -t succeeded." : "Apache configuration syntax is invalid."
            ))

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

        let developmentDirectories = publishedDevelopmentDirectories(project)
        if !developmentDirectories.isEmpty {
            let failedDirectories = developmentDirectories.filter { directory in
                !commandSucceeds(
                    "/usr/bin/curl",
                    [
                        "--silent",
                        "--show-error",
                        "--fail",
                        "--max-time", "5",
                        "--resolve", "\(project.primaryDomain):443:127.0.0.1",
                        "https://\(project.primaryDomain)/\(directory)/",
                        "--output", "/dev/null"
                    ]
                )
            }

            checks.append(.init(
                name: "Project folders",
                status: failedDirectories.isEmpty ? .passed : .failed,
                detail: failedDirectories.isEmpty
                    ? "Published root folders are reachable: " + developmentDirectories.joined(separator: ", ")
                    : "These project-root folders are not reachable: " + failedDirectories.joined(separator: ", ") + ". Repair can rebuild the VirtualHost aliases."
            ))
        }

        if project.networkEnabled, let port = project.networkPort {
            let networkManager = NetworkManager()
            let network = await networkManager.inspect()
            let listening = await networkManager.portIsListening(port)
            let responds = listening ? await networkManager.httpResponds(port) : false
            let listener = listening ? await networkManager.listenerProcess(port) : nil
            let expectedListener = listener?.lowercased() == "httpd" || listener?.lowercased() == "apache2"

            checks.append(.init(
                name: "LAN port",
                status: listening && expectedListener ? .passed : .failed,
                detail: {
                    if listening && expectedListener {
                        return "Port \(port) is owned by Apache."
                    }
                    if let listener {
                        return "Port \(port) is occupied by \(listener). Repair can move CodeLab to a free port without killing that process."
                    }
                    return "Port \(port) is not listening. Repair can rebuild the LAN listener."
                }()
            ))

            checks.append(.init(
                name: "LAN access",
                status: network.localIPv4 != nil && listening && responds ? .passed : .failed,
                detail: {
                    if let ip = network.localIPv4, listening, responds {
                        return "Available on http://\(ip):\(port)"
                    }
                    if network.localIPv4 == nil {
                        return "LAN mode is enabled but no active IPv4 address was detected."
                    }
                    if !listening {
                        return "LAN mode is enabled but Apache is not listening on port \(port)."
                    }
                    return "Apache is listening on port \(port), but the project HTTP check failed."
                }()
            ))
        } else {
            checks.append(.init(
                name: "LAN access",
                status: .passed,
                detail: "Disabled by default."
            ))
        }

        return ProjectDoctorReport(project: project, checks: checks)
    }

    private func publishedDevelopmentDirectories(
        _ project: LocalProject
    ) -> [String] {
        guard project.documentRoot != "." else { return [] }

        let fm = FileManager.default
        let root = URL(fileURLWithPath: project.rootPath, isDirectory: true)

        let privateDirectories: Set<String> = [
            project.documentRoot.lowercased(),
            "vendor",
            "node_modules",
            "storage",
            "cache",
            "tmp",
            "temp",
            "logs",
            "log",
            "database",
            "databases",
            "config",
            "configuration",
            "private",
            "secrets",
            "tests",
            "test"
        ]

        guard let values = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return values.compactMap { url -> String? in
            guard let info = try? url.resourceValues(
                forKeys: [.isDirectoryKey, .isHiddenKey]
            ),
            info.isDirectory == true,
            info.isHidden != true else {
                return nil
            }

            let name = url.lastPathComponent
            guard !name.hasPrefix("."),
                  !privateDirectories.contains(name.lowercased()) else {
                return nil
            }

            return name
        }
        .sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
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
