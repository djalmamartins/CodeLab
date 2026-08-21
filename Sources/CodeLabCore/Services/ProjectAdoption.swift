import Foundation

public actor ProjectAdoption {
    public init() {}

    public func audit(project: LocalProject, xamppRoot: String?) -> ProjectAudit {
        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)")
        let cert = support.appendingPathComponent("\(project.domain).pem").path
        let apache = xamppRoot.map { "\($0)/etc/extra/codelab/\(project.name).conf" }
        return ProjectAudit(
            metadata: fm.fileExists(atPath: "\(project.rootPath)/.codelab.json"),
            git: fm.fileExists(atPath: "\(project.rootPath)/.git"),
            env: fm.fileExists(atPath: "\(project.rootPath)/.env"),
            database: nil,
            certificate: fm.fileExists(atPath: cert),
            apacheVirtualHost: apache.map { fm.fileExists(atPath: $0) } ?? false
        )
    }

    public func prepareLocalFiles(project: LocalProject) throws {
        let fm = FileManager.default
        let envPath = "\(project.rootPath)/.env"
        if !fm.fileExists(atPath: envPath) {
            let env = """
            APP_ENV=local
            APP_URL=https://\(project.domain)

            DB_HOST=127.0.0.1
            DB_PORT=3306
            DB_NAME=\(project.databaseName)
            DB_USER=root
            DB_PASS=
            """
            try env.write(toFile: envPath, atomically: true, encoding: .utf8)
        }

        let metadata = CodeLabProjectMetadata(project: project)
        let data = try JSONEncoder.pretty.encode(metadata)
        try data.write(to: URL(fileURLWithPath: "\(project.rootPath)/.codelab.json"), options: .atomic)

        if !fm.fileExists(atPath: "\(project.rootPath)/.git"),
           let git = executable(named: "git") {
            try run(git, ["init"], cwd: project.rootPath)
        }
    }

    private func executable(named name: String) -> String? {
        ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/usr/bin/\(name)"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func run(_ executable: String, _ arguments: [String], cwd: String? = nil) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw NSError(domain: "CodeLab", code: Int(p.terminationStatus)) }
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
