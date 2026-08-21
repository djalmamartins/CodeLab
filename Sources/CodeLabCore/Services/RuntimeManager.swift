import Foundation

public actor RuntimeManager {
    public init() {}

    public func status(
        service: RuntimeService,
        xamppRoot: String?
    ) async -> RuntimeServiceStatus {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            return RuntimeServiceStatus(
                service: service,
                running: false,
                pid: nil,
                ports: [],
                detail: "Stopped • XAMPP not detected",
                controllerRunning: false,
                portOwners: []
            )
        }

        let pid = servicePID(service, xamppRoot: root)
        let alive = pid.map(processIsAlive) ?? false
        let health = serviceHealth(service, xamppRoot: root)
        let owners = service.defaultPorts.map {
            inspectPort($0, xamppRoot: root)
        }
        let xamppPorts = owners.filter(\.belongsToXAMPP).map(\.port)

        // Runtime truth:
        // 1. valid XAMPP PID file pointing to a live process;
        // 2. service-specific health probe (HTTP / mysqladmin ping);
        // 3. XAMPP-owned default-port listener.
        //
        // ctl.sh status is intentionally not used for detection because
        // multiple XAMPP macOS builds do not implement/report it consistently.
        let ownedPID = pid.flatMap { value in
            processBelongsToXAMPP(
                pid: value,
                service: service,
                xamppRoot: root
            ) ? value : nil
        }

        let running = ownedPID != nil || health || !xamppPorts.isEmpty

        var detail = running ? "Running" : "Stopped"
        if let pid, alive {
            detail += " • PID \(pid)"
        }
        if !xamppPorts.isEmpty {
            detail += " • " + xamppPorts.map { ":\($0)" }.joined(separator: " ")
        }

        let conflicts = owners.filter { $0.listening && !$0.belongsToXAMPP }
        if !conflicts.isEmpty {
            detail += " • \(conflicts.count) port conflict(s)"
        }

        return RuntimeServiceStatus(
            service: service,
            running: running,
            pid: ownedPID,
            ports: xamppPorts,
            detail: detail,
            controllerRunning: running,
            portOwners: owners
        )
    }

    public func allStatuses(
        xamppRoot: String?
    ) async -> [RuntimeServiceStatus] {
        var values: [RuntimeServiceStatus] = []
        for service in RuntimeService.allCases {
            values.append(
                await status(service: service, xamppRoot: xamppRoot)
            )
        }
        return values
    }

    // MARK: - Service Health

    private func serviceHealth(
        _ service: RuntimeService,
        xamppRoot: String
    ) -> Bool {
        switch service {
        case .apache:
            return apacheResponds()

        case .mariaDB:
            return mariaDBResponds(xamppRoot: xamppRoot)
        }
    }

    private func apacheResponds() -> Bool {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/curl") else {
            return false
        }

        let result = runStatus(
            "/usr/bin/curl",
            [
                "--silent",
                "--output", "/dev/null",
                "--max-time", "2",
                "--write-out", "%{http_code}",
                "http://127.0.0.1/"
            ]
        )

        guard result.exitCode == 0 else { return false }
        let code = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(code).map { (100...599).contains($0) } ?? false
    }

    private func mariaDBResponds(xamppRoot: String) -> Bool {
        let candidates = [
            "\(xamppRoot)/bin/mysqladmin",
            "\(xamppRoot)/bin/mariadb-admin"
        ]

        guard let admin = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            return false
        }

        let result = runStatus(
            admin,
            [
                "--host=127.0.0.1",
                "--user=root",
                "--connect-timeout=2",
                "ping"
            ]
        )

        let text = (result.output + result.error).lowercased()
        return result.exitCode == 0 || text.contains("mysqld is alive")
    }

    // MARK: - PID Files

    private func servicePID(
        _ service: RuntimeService,
        xamppRoot: String
    ) -> Int? {
        switch service {
        case .apache:
            let candidates = [
                "\(xamppRoot)/logs/httpd.pid",
                "\(xamppRoot)/var/run/httpd.pid",
                "\(xamppRoot)/var/run/apache2/httpd.pid"
            ]
            return firstLivePID(in: candidates)

        case .mariaDB:
            let explicit = [
                "\(xamppRoot)/var/mysql/mysql.pid",
                "\(xamppRoot)/var/mysql/mysqld.pid",
                "\(xamppRoot)/var/mysql/mariadb.pid"
            ]

            if let pid = firstLivePID(in: explicit) {
                return pid
            }

            let mysqlDir = URL(
                fileURLWithPath: "\(xamppRoot)/var/mysql",
                isDirectory: true
            )

            if let files = try? FileManager.default.contentsOfDirectory(
                at: mysqlDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) {
                let dynamic = files
                    .filter { $0.pathExtension == "pid" }
                    .map(\.path)

                return firstLivePID(in: dynamic)
            }

            return nil
        }
    }

    private func firstLivePID(in paths: [String]) -> Int? {
        for path in paths {
            guard let value = try? String(
                contentsOfFile: path,
                encoding: .utf8
            ) else {
                continue
            }

            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pid = Int(trimmed), processIsAlive(pid) else {
                continue
            }

            return pid
        }

        return nil
    }

    private func processIsAlive(_ pid: Int) -> Bool {
        let result = runStatus(
            "/bin/kill",
            ["-0", "\(pid)"]
        )
        return result.exitCode == 0
    }

    // MARK: - Start / Stop

    public func start(
        _ service: RuntimeService,
        xamppRoot: String?
    ) throws {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        if serviceIsRunning(service, xamppRoot: root) {
            return
        }

        try runXAMPPWrapper(service, action: "start", xamppRoot: root)

        guard waitForService(
            service,
            running: true,
            xamppRoot: root,
            timeout: 12
        ) else {
            throw ProjectEngineError.commandFailed(
                "\(service.rawValue) did not start. Check the XAMPP log."
            )
        }
    }

    public func stop(
        _ service: RuntimeService,
        xamppRoot: String?
    ) throws {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }

        if !serviceIsRunning(service, xamppRoot: root) {
            return
        }

        try runXAMPPWrapper(service, action: "stop", xamppRoot: root)

        if waitForService(
            service,
            running: false,
            xamppRoot: root,
            timeout: 8
        ) {
            return
        }

        // Last-resort graceful TERM is allowed only for the PID read from
        // XAMPP's own pid file and after confirming the command belongs to XAMPP.
        if let pid = servicePID(service, xamppRoot: root),
           processBelongsToXAMPP(
                pid: pid,
                service: service,
                xamppRoot: root
           ) {
            try runAsAdministrator("/bin/kill -TERM \(pid)")
        }

        guard waitForService(
            service,
            running: false,
            xamppRoot: root,
            timeout: 8
        ) else {
            throw ProjectEngineError.commandFailed(
                "\(service.rawValue) did not stop."
            )
        }
    }

    public func restart(
        _ service: RuntimeService,
        xamppRoot: String?
    ) throws {
        try stop(service, xamppRoot: xamppRoot)
        try start(service, xamppRoot: xamppRoot)
    }

    private func serviceIsRunning(
        _ service: RuntimeService,
        xamppRoot: String
    ) -> Bool {
        if let pid = servicePID(service, xamppRoot: xamppRoot),
           processIsAlive(pid),
           processBelongsToXAMPP(
                pid: pid,
                service: service,
                xamppRoot: xamppRoot
           ) {
            return true
        }

        return serviceHealth(service, xamppRoot: xamppRoot)
    }

    private func waitForService(
        _ service: RuntimeService,
        running expected: Bool,
        xamppRoot: String,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)

        repeat {
            if serviceIsRunning(service, xamppRoot: xamppRoot) == expected {
                return true
            }
            Thread.sleep(forTimeInterval: 0.30)
        } while Date() < deadline

        return serviceIsRunning(service, xamppRoot: xamppRoot) == expected
    }

    private func runXAMPPWrapper(
        _ service: RuntimeService,
        action: String,
        xamppRoot: String
    ) throws {
        let xampp = "\(xamppRoot)/xampp"

        guard FileManager.default.isExecutableFile(atPath: xampp) else {
            throw ProjectEngineError.toolMissing("XAMPP control script")
        }

        let suffix: String
        switch service {
        case .apache: suffix = "apache"
        case .mariaDB: suffix = "mysql"
        }

        try runAsAdministrator(
            "\(shellQuote(xampp)) \(action)\(suffix)"
        )
    }

    // MARK: - Process Verification

    private func processBelongsToXAMPP(
        pid: Int,
        service: RuntimeService,
        xamppRoot: String
    ) -> Bool {
        guard let command = commandForPID(pid) else {
            return false
        }

        switch service {
        case .apache:
            return command.contains("\(xamppRoot)/bin/httpd")
                || command.contains("\(xamppRoot)/apache2/bin/httpd")

        case .mariaDB:
            return command.contains("\(xamppRoot)/sbin/mysqld")
                || command.contains("\(xamppRoot)/bin/mysqld")
                || command.contains("\(xamppRoot)/bin/mariadbd")
                || command.contains("\(xamppRoot)/sbin/mariadbd")
        }
    }

    private func commandForPID(_ pid: Int) -> String? {
        let result = runStatus(
            "/bin/ps",
            ["-p", "\(pid)", "-o", "command="]
        )

        guard result.exitCode == 0 else { return nil }
        let value = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    // MARK: - Port Diagnostics

    private func inspectPort(
        _ port: Int,
        xamppRoot: String
    ) -> RuntimePortOwner {
        let candidates = ["/usr/sbin/lsof", "/usr/bin/lsof"]

        guard let lsof = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            return RuntimePortOwner(
                port: port,
                listening: false,
                pid: nil,
                processName: nil,
                command: nil,
                belongsToXAMPP: false
            )
        }

        let result = runStatus(
            lsof,
            ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fpct"]
        )

        guard result.exitCode == 0 else {
            return RuntimePortOwner(
                port: port,
                listening: false,
                pid: nil,
                processName: nil,
                command: nil,
                belongsToXAMPP: false
            )
        }

        var pid: Int?
        var name: String?

        for raw in result.output.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("p"), pid == nil {
                pid = Int(line.dropFirst())
            } else if line.hasPrefix("c"), name == nil {
                name = String(line.dropFirst())
            }
        }

        let command = pid.flatMap(commandForPID)
        let belongs = command?.contains(xamppRoot) == true

        return RuntimePortOwner(
            port: port,
            listening: true,
            pid: pid,
            processName: name,
            command: command,
            belongsToXAMPP: belongs
        )
    }

    // MARK: - Shell

    private struct CommandResult {
        let exitCode: Int32
        let output: String
        let error: String
    }

    private func runStatus(
        _ executable: String,
        _ arguments: [String]
    ) -> CommandResult {
        guard FileManager.default.fileExists(atPath: executable) else {
            return CommandResult(
                exitCode: -1,
                output: "",
                error: "Missing \(executable)"
            )
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return CommandResult(
                exitCode: -1,
                output: "",
                error: error.localizedDescription
            )
        }

        process.waitUntilExit()

        return CommandResult(
            exitCode: process.terminationStatus,
            output: String(
                data: stdout.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            ) ?? "",
            error: String(
                data: stderr.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            ) ?? ""
        )
    }

    private func runAsAdministrator(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script =
            "do shell script \"\(escaped)\" with administrator privileges"

        let result = runStatus(
            "/usr/bin/osascript",
            ["-e", script]
        )

        guard result.exitCode == 0 else {
            let message = (
                result.error.isEmpty ? result.output : result.error
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            throw ProjectEngineError.commandFailed(
                message.isEmpty ? "Runtime command failed." : message
            )
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
