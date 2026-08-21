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
    public typealias ProgressHandler = @MainActor @Sendable (ProjectCreationStep) -> Void
    private let backupManager = BackupManager()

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

        _ = try backupManager.createSnapshot(
            reason: "Before integrating \(project.name)",
            project: project,
            xamppRoot: xamppRoot
        )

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
        guard let mkcert = executable(named: "mkcert") else {
            throw ProjectEngineError.toolMissing("mkcert")
        }

        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/CodeLab/Certificates/\(project.name)",
                isDirectory: true
            )

        try fm.createDirectory(
            at: support,
            withIntermediateDirectories: true
        )

        // mkcert can generate a certificate even when its local CA has never
        // been trusted by macOS. Ensure the CA is installed before generating
        // project certificates. We preserve the logged-in user's HOME/CAROOT
        // while granting only the trust-store operation administrator rights.
        let userHome = fm.homeDirectoryForCurrentUser.path
        let caRoot = try mkcertCARoot(
            executable: mkcert
        )

        let trustScript = """
        export HOME=\(shellQuote(userHome))
        export CAROOT=\(shellQuote(caRoot))
        \(shellQuote(mkcert)) -install
        """

        try runWithAdministratorPrivileges(
            script: trustScript
        )

        let cert = support
            .appendingPathComponent("\(project.domain).pem")
            .path
        let key = support
            .appendingPathComponent("\(project.domain)-key.pem")
            .path

        _ = try run(
            executable: mkcert,
            arguments: [
                "-cert-file", cert,
                "-key-file", key,
                project.domain,
                project.primaryDomain,
                "*.\(project.domain)"
            ],
            environment: [
                "HOME": userHome,
                "CAROOT": caRoot
            ]
        )

        guard fm.fileExists(atPath: cert),
              fm.fileExists(atPath: key) else {
            throw ProjectEngineError.fileOperationFailed(
                "mkcert completed without creating the certificate/key."
            )
        }
    }

    private func mkcertCARoot(executable mkcert: String) throws -> String {
        let result = try run(
            executable: mkcert,
            arguments: ["-CAROOT"]
        )

        let value = result
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !value.isEmpty else {
            throw ProjectEngineError.commandFailed(
                "mkcert did not return its CA root."
            )
        }

        return value
    }

    private func developmentAliasBlock(
        project: LocalProject,
        documentRoot: String
    ) -> String {
        // When an application serves from /public, developers can still have
        // real browser-facing demo/docs/example folders at project root.
        // CodeLab exposes only top-level directories that are not known private
        // application/runtime directories. Hidden directories are never exposed.
        guard project.documentRoot != "." else { return "" }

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

        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ""
        }

        let directories = children.compactMap { url -> URL? in
            guard let values = try? url.resourceValues(
                forKeys: [.isDirectoryKey, .isHiddenKey]
            ),
            values.isDirectory == true,
            values.isHidden != true else {
                return nil
            }

            let name = url.lastPathComponent
            guard !name.hasPrefix("."),
                  !privateDirectories.contains(name.lowercased()) else {
                return nil
            }

            return url
        }
        .sorted {
            $0.lastPathComponent.localizedCaseInsensitiveCompare(
                $1.lastPathComponent
            ) == .orderedAscending
        }

        guard !directories.isEmpty else { return "" }

        return directories.map { directory in
            let name = directory.lastPathComponent
            let path = directory.path

            return """
                # CodeLab project-root development alias
                Alias "/\(name)" "\(path)"
                <Directory "\(path)">
                    Options Indexes FollowSymLinks
                    AllowOverride All
                    Require all granted
                    DirectoryIndex index.php index.html index.htm
                </Directory>
            """
        }
        .joined(separator: "\\n")
        + "\\n"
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
        let projectRootAliases = developmentAliasBlock(
            project: project,
            documentRoot: docRoot
        )

        let lanBlock: String
        if project.networkEnabled, let port = project.networkPort {
            lanBlock = """
            # CodeLab LAN access — intentionally HTTP by default for universal device testing.
            Listen \(port)
            <VirtualHost *:\(port)>
                ServerName codelab-lan-\(project.name)
                DocumentRoot \"\(docRoot)\"

                <Directory \"\(docRoot)\">
                    Options FollowSymLinks
                    AllowOverride All
                    Require all granted
                    DirectoryIndex index.php index.html index.htm
                </Directory>

                SetEnv CODELAB_LAN_ACCESS 1
                SetEnv CODELAB_LAN_PORT \(port)

                ErrorLog \"logs/codelab-\(project.name)-lan-error.log\"
                CustomLog \"logs/codelab-\(project.name)-lan-access.log\" combined
            </VirtualHost>
            """
        } else {
            lanBlock = ""
        }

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

        \(projectRootAliases)
            ErrorLog \"logs/codelab-\(project.name)-error.log\"
            CustomLog \"logs/codelab-\(project.name)-access.log\" combined
        </VirtualHost>

        \(lanBlock)
        """

        let temp = fm.temporaryDirectory.appendingPathComponent("codelab-\(UUID().uuidString).conf")
        try conf.write(to: temp, atomically: true, encoding: .utf8)

        let httpdConf = "\(xamppRoot)/etc/httpd.conf"
        let codeLabDir = "\(xamppRoot)/etc/extra/codelab"
        let destination = "\(codeLabDir)/\(project.name).conf"
        let apachectl = "\(xamppRoot)/bin/apachectl"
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

        # Reload VirtualHosts without bouncing the whole XAMPP stack.
        # If Apache is currently stopped, keep the valid config in place and
        # let the next normal Apache start load it.
        if /usr/bin/pgrep -f \(shellQuote(xamppRoot + "/bin/httpd")) >/dev/null 2>&1; then
          \(shellQuote(apachectl)) -k graceful
        fi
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


    public func repair(
        project: LocalProject,
        xamppRoot: String?
    ) async throws -> ProjectRepairResult {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: project.rootPath) else {
            return ProjectRepairResult(
                project: project,
                actions: [
                    RepairActionResult(
                        name: "Project folder",
                        detail: "Project directory does not exist; CodeLab will not recreate source code.",
                        succeeded: false
                    )
                ]
            )
        }

        _ = try backupManager.createSnapshot(
            reason: "Before Repair for \(project.name)",
            project: project,
            xamppRoot: root
        )

        var updated = project
        var actions: [RepairActionResult] = []
        let webRoot = updated.documentRoot == "."
            ? updated.rootPath
            : "\(updated.rootPath)/\(updated.documentRoot)"

        func record(_ name: String, _ detail: String, _ succeeded: Bool = true) {
            actions.append(.init(name: name, detail: detail, succeeded: succeeded))
        }

        // Entry point: create only when absent. Existing application files are never overwritten.
        let hasEntry = ["index.php", "index.html", "index.htm"].contains {
            fm.fileExists(atPath: "\(webRoot)/\($0)")
        }
        if !hasEntry {
            do {
                try fm.createDirectory(atPath: webRoot, withIntermediateDirectories: true)
                let starter = """
                <?php
                declare(strict_types=1);
                ?><!doctype html>
                <html lang="en">
                <head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>\(updated.name)</title></head>
                <body><h1>\(updated.name)</h1><p>Recovered by CodeLab Repair.</p></body>
                </html>
                """
                try starter.write(toFile: "\(webRoot)/index.php", atomically: true, encoding: .utf8)
                record("Entry point", "Created missing index.php without replacing existing source files.")
            } catch {
                record("Entry point", error.localizedDescription, false)
            }
        }

        // .htaccess: create only when missing.
        let htaccessPath = "\(webRoot)/.htaccess"
        if !fm.fileExists(atPath: htaccessPath) {
            do {
                let htaccess = """
                DirectoryIndex index.php index.html index.htm

                <IfModule mod_negotiation.c>
                    Options -MultiViews
                </IfModule>

                <IfModule mod_rewrite.c>
                    RewriteEngine On

                    RewriteCond %{REQUEST_FILENAME} -f [OR]
                    RewriteCond %{REQUEST_FILENAME} -d
                    RewriteRule ^ - [L]

                    RewriteCond %{DOCUMENT_ROOT}/index.php -f
                    RewriteRule ^ index.php [QSA,L]
                </IfModule>
                """
                try htaccess.write(toFile: htaccessPath, atomically: true, encoding: .utf8)
                record(".htaccess", "Created a missing CodeLab-safe .htaccess.")
            } catch {
                record(".htaccess", error.localizedDescription, false)
            }
        }

        do {
            try normalizePermissions(projectRoot: updated.rootPath)
            record("Permissions", "Applied u+rwX,go+rX; CodeLab never uses chmod 777.")
        } catch {
            record("Permissions", error.localizedDescription, false)
        }

        // Git is initialized only when requested and missing.
        if updated.gitEnabled && !fm.fileExists(atPath: "\(updated.rootPath)/.git") {
            do {
                guard let git = executable(named: "git") else {
                    throw ProjectEngineError.toolMissing("git")
                }
                _ = try run(executable: git, arguments: ["init"], cwd: updated.rootPath)
                record("Git", "Initialized missing Git repository.")
            } catch {
                record("Git", error.localizedDescription, false)
            }
        }

        // Database creation is idempotent and does not modify existing tables/data.
        do {
            try createDatabase(project: updated, xamppRoot: root)
            record("Database", "Confirmed database \(updated.databaseName). Existing data was not changed.")
        } catch {
            record("Database", error.localizedDescription, false)
        }

        if updated.httpsEnabled {
            do {
                // Repair always re-validates the mkcert trust chain and
                // regenerates the project certificate. This fixes the common
                // state where PEM files exist but macOS never trusted the CA.
                try generateCertificate(project: updated)
                record(
                    "HTTPS certificate",
                    "Reinstalled/confirmed the mkcert CA and regenerated the project certificate."
                )
            } catch {
                record("HTTPS certificate", error.localizedDescription, false)
            }
        }

        // Preserve a healthy CodeLab LAN port. If it belongs to another listener,
        // allocate a new free port instead of killing the other process.
        if updated.networkEnabled {
            let network = NetworkManager()
            let currentPort = updated.networkPort
            let configPath = "\(root)/etc/extra/codelab/\(updated.name).conf"
            let managedConfig = (try? String(contentsOfFile: configPath, encoding: .utf8)) ?? ""
            let currentManaged = currentPort.map { managedConfig.contains("Listen \($0)") } ?? false

            if let port = currentPort,
               await network.portIsListening(port) {
                let listener = (await network.listenerProcess(port))?.lowercased()
                let apacheOwnsPort = listener == "httpd" || listener == "apache2"

                if !apacheOwnsPort || !currentManaged {
                    if let replacement = await network.suggestedPort(projects: []) {
                        updated.networkPort = replacement
                        record(
                            "LAN port",
                            "Port \(port) is owned by \(listener ?? "another process"). Reassigned to \(replacement) instead of terminating it."
                        )
                    } else {
                        record("LAN port", "Port \(port) conflicts and no free replacement was found.", false)
                    }
                }
            } else if currentPort == nil {
                if let replacement = await network.suggestedPort(projects: []) {
                    updated.networkPort = replacement
                    record("LAN port", "Assigned missing LAN port \(replacement).")
                } else {
                    record("LAN port", "No free LAN port was found.", false)
                }
            }
        }

        // Metadata is CodeLab-owned and safe to rewrite after repairs.
        do {
            let metadata = CodeLabProjectMetadata(project: updated)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(metadata).write(
                to: URL(fileURLWithPath: "\(updated.rootPath)/.codelab.json"),
                options: .atomic
            )
            record("CodeLab metadata", "Updated .codelab.json to match repaired configuration.")
        } catch {
            record("CodeLab metadata", error.localizedDescription, false)
        }

        // DNS repair is intentionally limited to CodeLab's .lab resolver entries.
        if !localDNSResolves(updated.primaryDomain) {
            do {
                try repairLocalDNS()
                record("DNS .lab", "Repaired dnsmasq .lab resolver and flushed macOS DNS cache.")
            } catch {
                record("DNS .lab", error.localizedDescription, false)
            }
        }

        // Rebuild only this project's CodeLab-managed vhost. Manual Apache vhosts are untouched.
        do {
            try configureApache(project: updated, xamppRoot: root)
            record("Apache VirtualHost", "Rebuilt only \(updated.name).conf and validated apachectl -t.")
        } catch {
            record("Apache VirtualHost", error.localizedDescription, false)
        }

        return ProjectRepairResult(project: updated, actions: actions)
    }

    public func updateNetwork(
        project: LocalProject,
        enabled: Bool,
        port: Int?,
        xamppRoot: String?
    ) throws -> LocalProject {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        if enabled {
            guard let port, (1024...65535).contains(port) else {
                throw ProjectEngineError.commandFailed("A valid LAN port is required.")
            }
        }

        _ = try backupManager.createSnapshot(
            reason: enabled
                ? "Before enabling LAN for \(project.name)"
                : "Before disabling LAN for \(project.name)",
            project: project,
            xamppRoot: root
        )

        var updated = project
        updated.networkEnabled = enabled
        updated.networkPort = enabled ? port : nil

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

    public func updateDomains(project: LocalProject, subdomains: [String], xamppRoot: String?) throws -> LocalProject {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        _ = try backupManager.createSnapshot(
            reason: "Before updating domains for \(project.name)",
            project: project,
            xamppRoot: root
        )

        var updated = project
        updated.subdomains = LocalProject.normalizedSubdomains(subdomains)

        // Domain changes also re-confirm mkcert trust. The wildcard
        // certificate covers every first-level subdomain, but older projects
        // may have PEM files created before the CA was installed in macOS.
        try generateCertificate(project: updated)

        try configureApache(
            project: updated,
            xamppRoot: root
        )

        // Do not report success until every configured host can complete a
        // local HTTPS connection through the newly-loaded Apache VirtualHost.
        try validateLocalHosts(
            project: updated
        )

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

        _ = try backupManager.createSnapshot(
            reason: "Before regenerating HTTPS for \(project.name)",
            project: project,
            xamppRoot: root
        )

        let fm = FileManager.default
        let certDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab/Certificates/\(project.name)")
        if fm.fileExists(atPath: certDir.path) {
            try? fm.removeItem(at: certDir)
        }
        try generateCertificate(project: project)
        try configureApache(project: project, xamppRoot: root)
    }

    private func validateLocalHosts(
        project: LocalProject
    ) throws {
        let hosts = [project.primaryDomain] + project.subdomainHosts

        for host in hosts {
            _ = try run(
                executable: "/usr/bin/curl",
                arguments: [
                    "--silent",
                    "--show-error",
                    "--max-time", "6",
                    "--resolve", "\(host):443:127.0.0.1",
                    "https://\(host)/",
                    "--output", "/dev/null"
                ]
            )
        }
    }

    private func localDNSResolves(_ hostname: String) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/dscacheutil"),
              let output = try? run(
                executable: "/usr/bin/dscacheutil",
                arguments: ["-q", "host", "-a", "name", hostname]
              ) else {
            return false
        }
        return output.contains("127.0.0.1")
    }

    private func repairLocalDNS() throws {
        let fm = FileManager.default
        let brew: String
        let dnsmasqConfig: String

        if fm.isExecutableFile(atPath: "/opt/homebrew/bin/brew") {
            brew = "/opt/homebrew/bin/brew"
            dnsmasqConfig = "/opt/homebrew/etc/dnsmasq.conf"
        } else if fm.isExecutableFile(atPath: "/usr/local/bin/brew") {
            brew = "/usr/local/bin/brew"
            dnsmasqConfig = "/usr/local/etc/dnsmasq.conf"
        } else {
            throw ProjectEngineError.toolMissing("Homebrew")
        }

        guard executable(named: "dnsmasq") != nil else {
            throw ProjectEngineError.toolMissing("dnsmasq")
        }

        let script = """
        set -e
        mkdir -p \(shellQuote((dnsmasqConfig as NSString).deletingLastPathComponent))
        touch \(shellQuote(dnsmasqConfig))
        if ! grep -Fq 'address=/.lab/127.0.0.1' \(shellQuote(dnsmasqConfig)); then
          printf '\\n# CodeLab local development\\naddress=/.lab/127.0.0.1\\n' >> \(shellQuote(dnsmasqConfig))
        fi
        mkdir -p /etc/resolver
        printf 'nameserver 127.0.0.1\\n' > /etc/resolver/lab
        \(shellQuote(brew)) services restart dnsmasq >/dev/null 2>&1 || true
        dscacheutil -flushcache || true
        killall -HUP mDNSResponder || true
        """
        try runWithAdministratorPrivileges(script: script)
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
    private func run(
        executable: String,
        arguments: [String],
        cwd: String? = nil,
        environment: [String: String]? = nil
    ) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        if let environment {
            process.environment = ProcessInfo.processInfo.environment.merging(
                environment,
                uniquingKeysWith: { _, new in new }
            )
        }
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
