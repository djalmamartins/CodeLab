import Foundation

public actor NetworkManager {
    public init() {}

    public func inspect() -> NetworkStatus {
        let interface = defaultInterface()
        let ip = interface.flatMap(ipv4(for:)) ?? fallbackIPv4()
        let firewall = firewallState()
        let wifiLike = interface.map { $0.hasPrefix("en") } ?? false

        return NetworkStatus(
            interfaceName: interface,
            localIPv4: ip,
            firewallEnabled: firewall,
            wifiLikeNetwork: wifiLike
        )
    }

    public func suggestedPort(
        projects: [LocalProject],
        startingAt: Int = 8081
    ) -> Int? {
        let used = Set(projects.compactMap(\.networkPort))
        for port in startingAt...8999 {
            if !used.contains(port) && portIsFree(port) {
                return port
            }
        }
        return nil
    }

    public func httpResponds(_ port: Int) -> Bool {
        let candidates = ["/usr/bin/curl", "/opt/homebrew/bin/curl", "/usr/local/bin/curl"]
        guard let curl = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { return false }

        let status = runStatus(
            curl,
            [
                "--silent",
                "--show-error",
                "--fail",
                "--output", "/dev/null",
                "--max-time", "4",
                "--write-out", "%{http_code}",
                "http://127.0.0.1:\(port)/"
            ]
        )

        return status == 0
    }

    public func listenerProcess(_ port: Int) -> String? {
        let candidates = ["/usr/sbin/lsof", "/usr/bin/lsof"]
        guard let lsof = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }), let output = run(
            lsof,
            ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-F", "c"]
        ) else {
            return nil
        }

        return output
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .first(where: { $0.hasPrefix("c") })
            .map { String($0.dropFirst()) }
    }

    public func portIsListening(_ port: Int) -> Bool {
        let candidates = ["/usr/sbin/lsof", "/usr/bin/lsof"]
        guard let lsof = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { return false }

        return runStatus(
            lsof,
            ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN"]
        ) == 0
    }

    private func portIsFree(_ port: Int) -> Bool {
        !portIsListening(port)
    }

    private func defaultInterface() -> String? {
        guard let output = run("/sbin/route", ["-n", "get", "default"]) else {
            return nil
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("interface:") else { continue }
            return line
                .replacingOccurrences(of: "interface:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private func ipv4(for interface: String) -> String? {
        let candidates = ["/usr/sbin/ipconfig", "/usr/bin/ipconfig"]
        guard let executable = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { return nil }

        return run(executable, ["getifaddr", interface])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonLoopbackIPv4
    }

    private func fallbackIPv4() -> String? {
        guard let output = run("/sbin/ifconfig", []) else { return nil }

        let pattern = #"\binet\s+(?!127\.)(\d{1,3}(?:\.\d{1,3}){3})\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let ns = output as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: output, range: range),
              match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1)).nonLoopbackIPv4
    }

    private func firewallState() -> Bool? {
        let executable = "/usr/libexec/ApplicationFirewall/socketfilterfw"
        guard FileManager.default.isExecutableFile(atPath: executable),
              let output = run(executable, ["--getglobalstate"]) else {
            return nil
        }

        let lower = output.lowercased()
        if lower.contains("enabled") { return true }
        if lower.contains("disabled") { return false }
        return nil
    }

    private func run(_ executable: String, _ arguments: [String]) -> String? {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do { try process.run() } catch { return nil }
        process.waitUntilExit()

        guard process.terminationStatus == 0 else { return nil }
        return String(
            data: pipe.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        )
    }

    private func runStatus(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}

private extension String {
    var nonLoopbackIPv4: String? {
        guard !isEmpty, self != "127.0.0.1", !hasPrefix("169.254.") else {
            return nil
        }
        return self
    }
}
