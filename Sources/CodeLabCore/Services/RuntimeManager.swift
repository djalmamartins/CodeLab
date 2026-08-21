import Foundation

public actor RuntimeManager {
    public init() {}

    public func status(service: RuntimeService, xamppRoot: String?) async -> RuntimeServiceStatus {
        let root = xamppRoot ?? XAMPPDetector.detectRoot()
        let processName: String
        switch service {
        case .apache: processName = "httpd"
        case .mariaDB: processName = "mysqld"
        }

        let pids = processIDs(named: processName)
        let ports = service.defaultPorts.filter { portIsListening($0) }
        let running = !pids.isEmpty || !ports.isEmpty

        var detail = running ? "Running" : "Stopped"
        if !ports.isEmpty {
            detail += " • " + ports.map { ":\($0)" }.joined(separator: " ")
        }
        if root == nil { detail += " • XAMPP not detected" }

        return RuntimeServiceStatus(
            service: service,
            running: running,
            pid: pids.first,
            ports: ports,
            detail: detail
        )
    }

    public func allStatuses(xamppRoot: String?) async -> [RuntimeServiceStatus] {
        var values: [RuntimeServiceStatus] = []
        for service in RuntimeService.allCases {
            values.append(await status(service: service, xamppRoot: xamppRoot))
        }
        return values
    }

    public func start(_ service: RuntimeService, xamppRoot: String?) throws {
        try perform(service, action: "start", xamppRoot: xamppRoot)
    }

    public func stop(_ service: RuntimeService, xamppRoot: String?) throws {
        try perform(service, action: "stop", xamppRoot: xamppRoot)
    }

    public func restart(_ service: RuntimeService, xamppRoot: String?) throws {
        try perform(service, action: "restart", xamppRoot: xamppRoot)
    }

    private func perform(_ service: RuntimeService, action: String, xamppRoot: String?) throws {
        guard let root = xamppRoot ?? XAMPPDetector.detectRoot() else {
            throw ProjectEngineError.xamppNotFound
        }
        let xampp = "\(root)/xampp"
        guard FileManager.default.isExecutableFile(atPath: xampp) else {
            throw ProjectEngineError.toolMissing("XAMPP control script")
        }

        let suffix: String
        switch service {
        case .apache: suffix = "apache"
        case .mariaDB: suffix = "mysql"
        }
        let command = "\(action)\(suffix)"
        try runAsAdministrator("'\(xampp.replacingOccurrences(of: "'", with: "'\\''"))' \(command)")
    }

    private func processIDs(named name: String) -> [Int] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-x", name]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return [] }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        return output.split(whereSeparator: \.isNewline).compactMap { Int($0) }
    }

    private func portIsListening(_ port: Int) -> Bool {
        let candidates = ["/usr/sbin/lsof", "/usr/bin/lsof"]
        guard let lsof = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: lsof)
        process.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private func runAsAdministrator(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? "Runtime command failed."
            throw ProjectEngineError.commandFailed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
