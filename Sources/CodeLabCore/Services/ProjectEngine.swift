import Foundation

public enum ProjectCreationStep: String, Sendable {
    case folders = "Creating project folders"
    case files = "Writing starter files"
    case git = "Initializing Git"
    case database = "Creating database"
    case certificate = "Generating HTTPS certificate"
    case apache = "Configuring Apache"
    case complete = "Project created"
}

public struct ProjectCreationResult: Sendable {
    public let project: LocalProject
    public let warnings: [String]

    public init(project: LocalProject, warnings: [String] = []) {
        self.project = project
        self.warnings = warnings
    }
}

public enum ProjectEngineError: LocalizedError, Sendable {
    case invalidName
    case projectExists(String)
    case xamppNotFound
    case toolMissing(String)
    case commandFailed(String)
    case fileOperationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidName: return "Invalid project name."
        case .projectExists(let path): return "A project already exists at \(path)."
        case .xamppNotFound: return "XAMPP was not found."
        case .toolMissing(let name): return "Required tool not found: \(name)."
        case .commandFailed(let message): return message
        case .fileOperationFailed(let message): return message
        }
    }
}

public actor ProjectEngine {
    public typealias ProgressHandler = @Sendable (ProjectCreationStep) async -> Void

    public init() {}

    public func create(
        project: LocalProject,
        template: ProjectTemplateKind = .php,
        xamppRoot: String?,
        progress: ProgressHandler? = nil
    ) async throws -> ProjectCreationResult {
        guard ProjectName.isValid(project.name) else { throw ProjectEngineError.invalidName }
        guard let xamppRoot = xamppRoot ?? XAMPPDetector.detectRoot() else { throw ProjectEngineError.xamppNotFound }

        let fm = FileManager.default
        if fm.fileExists(atPath: project.rootPath) {
            throw ProjectEngineError.projectExists(project.rootPath)
        }

        var warnings: [String] = []
        do {
            await progress?(.folders)
            try createFolders(project: project)

            await progress?(.files)
            try createStarterFiles(project: project, template: template)
            try normalizePermissions(projectRoot: project.rootPath)

            if project.gitEnabled {
                await progress?(.git)
                if let git = executable(named: "git") {
                    _ = try run(executable: git, arguments: ["init"], cwd: project.rootPath)
                } else {
                    warnings.append("Git was not found; repository was not initialized.")
                }
            }

            await progress?(.database)
            do {
                try createDatabase(project: project, xamppRoot: xamppRoot)
            } catch {
                warnings.append("Database: \(error.localizedDescription)")
            }

            if project.httpsEnabled {
                await progress?(.certificate)
                try generateCertificate(project: project)
            }

            await progress?(.apache)
            try configureApache(project: project, xamppRoot: xamppRoot)

            await progress?(.complete)
            return ProjectCreationResult(project: project, warnings: warnings)
        } catch {
            // Only remove the freshly-created project directory. System configuration is
            // installed only after all local project files/certificates are ready.
            try? fm.removeItem(atPath: project.rootPath)
            throw error
        }
    }


    public func integrate(
        project: LocalProject,
        xamppRoot: String?,
        progress: ProgressHandler? = nil
    ) async throws -> ProjectCreationResult {
        guard ProjectName.isValid(project.name) else { throw ProjectEngineError.invalidName }
        guard let xamppRoot = xamppRoot ?? XAMPPDetector.detectRoot() else { throw ProjectEngineError.xamppNotFound }
        let fm = FileManager.default
        guard fm.fileExists(atPath: project.rootPath) else {
            throw ProjectEngineError.fileOperationFailed("Project folder was not found: \(project.rootPath)")
        }

        var resolvedProject = project
        resolvedProject.documentRoot = ProjectDiscovery.resolvedDocumentRoot(
            projectRoot: URL(fileURLWithPath: resolvedProject.rootPath),
            preferred: project.documentRoot
        )
        try normalizePermissions(projectRoot: resolvedProject.rootPath)

        var warnings: [String] = []

        await progress?(.files)
        let envPath = "\(resolvedProject.rootPath)/.env"
        if !fm.fileExists(atPath: envPath) {
            let env = """
            APP_ENV=local
            APP_URL=\(resolvedProject.primaryURL)

            DB_HOST=127.0.0.1
            DB_PORT=3306
            DB_NAME=\(resolvedProject.databaseName)
            DB_USER=root
            DB_PASS=
            """
            try env.write(toFile: envPath, atomically: true, encoding: .utf8)
        }

        let webRoot = resolvedProject.documentRoot == "."
            ? resolvedProject.rootPath
            : "\(resolvedProject.rootPath)/\(resolvedProject.documentRoot)"
        let entryFiles = ["index.php", "index.html", "index.htm"]
        let hasEntryPoint = entryFiles.contains { fm.fileExists(atPath: "\(webRoot)/\($0)") }
        if !hasEntryPoint {
            let starterIndex = """
            <?php
            declare(strict_types=1);
            ?><!doctype html>
            <html lang="pt-BR">
            <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title>\(resolvedProject.name)</title>
            </head>
            <body>
                <h1>\(resolvedProject.name)</h1>
                <p>Projeto integrado ao CodeLab.</p>
            </body>
            </html>
            """
            try starterIndex.write(toFile: "\(webRoot)/index.php", atomically: true, encoding: .utf8)
        }

        let htaccessPath = "\(webRoot)/.htaccess"
        if !fm.fileExists(atPath: htaccessPath) {
            let htaccess = """
            Options -Indexes

            <IfModule mod_rewrite.c>
                RewriteEngine On

                RewriteCond %{REQUEST_FILENAME} !-f
                RewriteCond %{REQUEST_FILENAME} !-d
                RewriteCond %{DOCUMENT_ROOT}/index.php -f
                RewriteRule ^ index.php [L,QSA]
            </IfModule>
            """
            try htaccess.write(toFile: htaccessPath, atomically: true, encoding: .utf8)
        }

        if resolvedProject.gitEnabled && !fm.fileExists(atPath: "\(resolvedProject.rootPath)/.git") {
            await progress?(.git)
            if let git = executable(named: "git") {
                _ = try run(executable: git, arguments: ["init"], cwd: resolvedProject.rootPath)
            } else {
                warnings.append("Git was not found; repository was not initialized.")
            }
        }

        await progress?(.database)
        do {
            try createDatabase(project: resolvedProject, xamppRoot: xamppRoot)
        } catch {
            warnings.append("Database: \(error.localizedDescription)")
        }

        if resolvedProject.httpsEnabled {
            let certDir = fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)", isDirectory: true)
            let cert = certDir.appendingPathComponent("\(resolvedProject.domain).pem").path
            if !fm.fileExists(atPath: cert) {
                await progress?(.certificate)
                try generateCertificate(project: resolvedProject)
            }
        }

        await progress?(.apache)
        try configureApache(project: resolvedProject, xamppRoot: xamppRoot)

        let metadata = CodeLabProjectMetadata(project: resolvedProject)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(metadata).write(
            to: URL(fileURLWithPath: "\(resolvedProject.rootPath)/.codelab.json"),
            options: .atomic
        )

        await progress?(.complete)
        return ProjectCreationResult(project: resolvedProject, warnings: warnings)
    }

    private func createFolders(project: LocalProject) throws {
        let fm = FileManager.default
        let folders = [
            project.rootPath,
            "\(project.rootPath)/public",
            "\(project.rootPath)/public/assets",
            "\(project.rootPath)/public/assets/css",
            "\(project.rootPath)/public/assets/js",
            "\(project.rootPath)/public/assets/images",
            "\(project.rootPath)/storage"
        ]
        do {
            for folder in folders {
                try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
            }
        } catch {
            throw ProjectEngineError.fileOperationFailed("Could not create project folders: \(error.localizedDescription)")
        }
    }

    private func createStarterFiles(project: LocalProject, template: ProjectTemplateKind) throws {
        let index: String
        if template == .api {
            index = """
            <?php
            declare(strict_types=1);
            header('Content-Type: application/json; charset=utf-8');
            echo json_encode([
                'project' => '\(project.name)',
                'status' => 'ok',
                'url' => '\(project.primaryURL)'
            ], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
            """
        } else {
            index = """
            <?php
            declare(strict_types=1);

            ?><!doctype html>
            <html lang="pt-BR">
            <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title>\(project.name)</title>
                <style>
                    body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#08111f;color:#f5f7ff;display:grid;place-items:center;min-height:100vh;margin:0}
                    main{max-width:680px;padding:48px;border:1px solid #25324a;border-radius:24px;background:#101a2b;text-align:center}
                    strong{color:#8b5cf6} code{color:#38bdf8}
                </style>
            </head>
            <body><main><h1>\(project.name) está pronto.</h1><p>Template <strong>\(template.rawValue)</strong></p><p><code>\(project.primaryURL)</code></p></main></body>
            </html>
            """
        }

        let env = """
        APP_ENV=local
        APP_URL=\(project.primaryURL)

        DB_HOST=127.0.0.1
        DB_PORT=3306
        DB_NAME=\(project.databaseName)
        DB_USER=root
        DB_PASS=
        """

        let gitignore = """
        .DS_Store
        .env.local
        vendor/
        node_modules/
        storage/*.log
        """

        let htaccess = """
        Options -Indexes

        <IfModule mod_rewrite.c>
            RewriteEngine On

            # Preserve existing files and directories.
            RewriteCond %{REQUEST_FILENAME} !-f
            RewriteCond %{REQUEST_FILENAME} !-d

            # Front-controller fallback when index.php is present.
            RewriteCond %{DOCUMENT_ROOT}/index.php -f
            RewriteRule ^ index.php [L,QSA]
        </IfModule>
        """

        do {
            let fm = FileManager.default
            switch template {
            case .empty:
                break
            case .php:
                try fm.createDirectory(atPath: "\(project.rootPath)/source", withIntermediateDirectories: true)
            case .organic:
                try fm.createDirectory(atPath: "\(project.rootPath)/public/assets/css", withIntermediateDirectories: true)
                try fm.createDirectory(atPath: "\(project.rootPath)/public/assets/js", withIntermediateDirectories: true)
                try "/* Organic UI project */\n".write(toFile: "\(project.rootPath)/public/assets/css/organic.css", atomically: true, encoding: .utf8)
                try "// Organic UI project\n".write(toFile: "\(project.rootPath)/public/assets/js/organic.js", atomically: true, encoding: .utf8)
            case .movesOS:
                for folder in ["source", "storage", "config", "public/assets"] {
                    try fm.createDirectory(atPath: "\(project.rootPath)/\(folder)", withIntermediateDirectories: true)
                }
            case .api:
                try fm.createDirectory(atPath: "\(project.rootPath)/source/Api", withIntermediateDirectories: true)
            }

            try index.write(toFile: "\(project.rootPath)/public/index.php", atomically: true, encoding: .utf8)
            try env.write(toFile: "\(project.rootPath)/.env", atomically: true, encoding: .utf8)
            try gitignore.write(toFile: "\(project.rootPath)/.gitignore", atomically: true, encoding: .utf8)
            let htaccessPath = "\(project.rootPath)/\(project.documentRoot == "." ? "" : project.documentRoot + "/").htaccess"
            try htaccess.write(toFile: htaccessPath, atomically: true, encoding: .utf8)
            let metadata = CodeLabProjectMetadata(project: project)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(metadata).write(to: URL(fileURLWithPath: "\(project.rootPath)/.codelab.json"), options: .atomic)
        } catch {
            throw ProjectEngineError.fileOperationFailed("Could not write starter files: \(error.localizedDescription)")
        }
    }

    private func createDatabase(project: LocalProject, xamppRoot: String) throws {
        let mysqlCandidates = [
            "\(xamppRoot)/bin/mysql",
            "\(xamppRoot)/bin/mariadb"
        ]
        guard let mysql = mysqlCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ProjectEngineError.toolMissing("XAMPP mysql client")
        }
        let safeDB = project.databaseName.replacingOccurrences(of: "`", with: "")
        let sql = "CREATE DATABASE IF NOT EXISTS `\(safeDB)` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
        _ = try run(executable: mysql, arguments: ["-u", "root", "-e", sql])
    }

    private func generateCertificate(project: LocalProject) throws {
        guard let mkcert = executable(named: "mkcert") else { throw ProjectEngineError.toolMissing("mkcert") }
        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)", isDirectory: true)
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        let cert = support.appendingPathComponent("\(project.domain).pem").path
        let key = support.appendingPathComponent("\(project.domain)-key.pem").path
        _ = try run(
            executable: mkcert,
            arguments: ["-cert-file", cert, "-key-file", key, project.domain, project.primaryDomain, "*.\(project.domain)"]
        )
    }

    private func configureApache(project: LocalProject, xamppRoot: String) throws {
        let fm = FileManager.default
        let certDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)", isDirectory: true)
        let cert = certDir.appendingPathComponent("\(project.domain).pem").path
        let key = certDir.appendingPathComponent("\(project.domain)-key.pem").path
        let docRoot = "\(project.rootPath)/\(project.documentRoot)"

        let aliases = project.subdomainHosts
        let aliasLine = aliases.isEmpty ? "" : "    ServerAlias " + aliases.joined(separator: " ") + "\n"

        let conf = """
        # Managed by CodeLab — \(project.name)
        # Primary: https://\(project.primaryDomain)

        # Bare domain is never canonical.
        <VirtualHost *:80>
            ServerName \(project.domain)
            Redirect permanent / https://\(project.primaryDomain)/
        </VirtualHost>

        # www and registered subdomains preserve their hostname while upgrading to HTTPS.
        <VirtualHost *:80>
            ServerName \(project.primaryDomain)
        \(aliasLine)    RewriteEngine On
            RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]
        </VirtualHost>

        # Bare HTTPS also redirects to canonical www.
        <VirtualHost *:443>
            ServerName \(project.domain)

            SSLEngine on
            SSLCertificateFile \"\(cert)\"
            SSLCertificateKeyFile \"\(key)\"

            Redirect permanent / https://\(project.primaryDomain)/
        </VirtualHost>

        # Canonical www host plus registered subdomains.
        <VirtualHost *:443>
            ServerName \(project.primaryDomain)
        \(aliasLine)    DocumentRoot \"\(docRoot)\"

            SSLEngine on
            SSLCertificateFile \"\(cert)\"
            SSLCertificateKeyFile \"\(key)\"

            <Directory \"\(docRoot)\">
                Options FollowSymLinks
                AllowOverride All
                Require all granted
                DirectoryIndex index.php index.html index.htm
            </Directory>

            ErrorLog \"logs/codelab-\(project.name)-error.log\"
            CustomLog \"logs/codelab-\(project.name)-access.log\" combined
        </VirtualHost>
        """

        let temp = fm.temporaryDirectory.appendingPathComponent("codelab-\(UUID().uuidString).conf")
        try conf.write(to: temp, atomically: true, encoding: .utf8)

        let httpdConf = "\(xamppRoot)/etc/httpd.conf"
        let codeLabDir = "\(xamppRoot)/etc/extra/codelab"
        let destination = "\(codeLabDir)/\(project.name).conf"
        let apachectl = "\(xamppRoot)/bin/apachectl"
        let xampp = "\(xamppRoot)/xampp"
        let includeLine = "Include \"etc/extra/codelab/*.conf\""

        let privilegedScript = """
        set -e
        mkdir -p \(shellQuote(codeLabDir))
        cp \(shellQuote(temp.path)) \(shellQuote(destination))
        chmod 644 \(shellQuote(destination))
        if ! grep -Fq \(shellQuote(includeLine)) \(shellQuote(httpdConf)); then
          cp \(shellQuote(httpdConf)) \(shellQuote(httpdConf + ".codelab-backup"))
          printf '\\n# CodeLab managed virtual hosts\\n%s\\n' \(shellQuote(includeLine)) >> \(shellQuote(httpdConf))
        fi
        if ! \(shellQuote(apachectl)) -t; then
          rm -f \(shellQuote(destination))
          exit 42
        fi
        \(shellQuote(xampp)) restartapache
        """

        defer { try? fm.removeItem(at: temp) }
        try runWithAdministratorPrivileges(script: privilegedScript)
    }



    @available(*, deprecated, message: "Use RuntimeManager to control Apache and MariaDB independently.")
    public func restartXAMPP(xamppRoot: String?) throws {
        guard let xamppRoot = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }
        let xampp = "\(xamppRoot)/xampp"
        guard FileManager.default.isExecutableFile(atPath: xampp) else {
            throw ProjectEngineError.toolMissing("XAMPP control script")
        }

        let script = """
        set -e
        \(shellQuote(xampp)) restartapache
        \(shellQuote(xampp)) restartmysql
        """
        try runWithAdministratorPrivileges(script: script)
    }

    public func initializeGitAndCommit(project: LocalProject) throws {
        guard let git = executable(named: "git") else {
            throw ProjectEngineError.toolMissing("git")
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: "\(project.rootPath)/.git") {
            _ = try run(executable: git, arguments: ["init"], cwd: project.rootPath)
        }
        _ = try run(executable: git, arguments: ["add", "."], cwd: project.rootPath)
        // Commit only when there are staged changes. A missing user.name/user.email is
        // reported to the UI instead of silently changing global Git configuration.
        let staged = try run(executable: git, arguments: ["diff", "--cached", "--name-only"], cwd: project.rootPath)
        if !staged.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = try run(executable: git, arguments: ["commit", "-m", "Initial CodeLab setup"], cwd: project.rootPath)
        }
    }


    public func updateDomains(project: LocalProject, subdomains: [String], xamppRoot: String?) throws -> LocalProject {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        var updated = project
        updated.subdomains = LocalProject.normalizedSubdomains(subdomains)

        // The wildcard certificate already covers all first-level subdomains.
        // Regenerate only if the certificate is missing.
        let fm = FileManager.default
        let certDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(updated.name)")
        let cert = certDir.appendingPathComponent("\(updated.domain).pem").path
        let key = certDir.appendingPathComponent("\(updated.domain)-key.pem").path
        if !fm.fileExists(atPath: cert) || !fm.fileExists(atPath: key) {
            try generateCertificate(project: updated)
        }

        try configureApache(project: updated, xamppRoot: root)

        let metadata = CodeLabProjectMetadata(project: updated)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(metadata).write(
            to: URL(fileURLWithPath: "\(updated.rootPath)/.codelab.json"),
            options: .atomic
        )
        return updated
    }

    public func regenerateHTTPS(project: LocalProject, xamppRoot: String?) throws {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }
        let fm = FileManager.default
        let certDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)")
        if fm.fileExists(atPath: certDir.path) {
            try? fm.removeItem(at: certDir)
        }
        try generateCertificate(project: project)
        try configureApache(project: project, xamppRoot: root)
    }

    private func normalizePermissions(projectRoot: String) throws {
        // Safe web-development permissions: owner can write; Apache/other users can
        // read files and traverse directories. This intentionally avoids chmod 777.
        _ = try run(
            executable: "/bin/chmod",
            arguments: ["-R", "u+rwX,go+rX", projectRoot]
        )
    }

    private func executable(named name: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        if let direct = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return direct
        }
        if let result = try? run(executable: "/usr/bin/which", arguments: [name]), !result.isEmpty {
            return result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    @discardableResult
    private func run(executable: String, arguments: [String], cwd: String? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch {
            throw ProjectEngineError.commandFailed("Could not run \(executable): \(error.localizedDescription)")
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw ProjectEngineError.commandFailed(output.isEmpty ? "Command failed: \(executable)" : output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    private func runWithAdministratorPrivileges(script: String) throws {
        let escapedForAppleScript = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let appleScript = "do shell script \"/bin/bash -lc \\\"" + escapedForAppleScript + "\\\"\" with administrator privileges"
        _ = try run(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
