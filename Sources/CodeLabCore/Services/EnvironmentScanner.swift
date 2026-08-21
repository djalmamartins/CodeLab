import Foundation

public struct EnvironmentScanner: EnvironmentScanning {
    private let shell = ShellRunner()

    public init() {}

    public func scan() async -> EnvironmentReport {
        let xamppRoot = XAMPPDetector.detectRoot()
        var tools: [ToolStatus] = []

        tools.append(await detect("PHP", candidates: [
            xamppRoot.map { "\($0)/bin/php" },
            "/opt/homebrew/bin/php",
            "/usr/local/bin/php",
            "/usr/bin/php"
        ].compactMap { $0 }, versionArguments: ["-v"]))

        tools.append(await detect("Apache", candidates: [
            xamppRoot.map { "\($0)/bin/httpd" },
            "/opt/homebrew/bin/httpd",
            "/usr/local/bin/httpd",
            "/usr/sbin/httpd"
        ].compactMap { $0 }, versionArguments: ["-v"]))

        tools.append(await detect("MariaDB", candidates: [
            xamppRoot.map { "\($0)/bin/mysql" },
            "/opt/homebrew/bin/mysql",
            "/usr/local/bin/mysql"
        ].compactMap { $0 }, versionArguments: ["--version"]))

        tools.append(await detect("mkcert", candidates: ["/opt/homebrew/bin/mkcert", "/usr/local/bin/mkcert"], versionArguments: ["-version"]))
        tools.append(await detect("dnsmasq", candidates: ["/opt/homebrew/sbin/dnsmasq", "/usr/local/sbin/dnsmasq"], versionArguments: ["--version"]))
        tools.append(await detect("Git", candidates: ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"], versionArguments: ["--version"]))
        tools.append(await detect("Composer", candidates: ["/opt/homebrew/bin/composer", "/usr/local/bin/composer", xamppRoot.map { "\($0)/bin/composer" }].compactMap { $0 }, versionArguments: ["--version"]))
        tools.append(await detect("Node", candidates: ["/opt/homebrew/bin/node", "/usr/local/bin/node"], versionArguments: ["--version"]))

        return EnvironmentReport(generatedAt: Date(), xamppRoot: xamppRoot, tools: tools)
    }

    private func detect(_ name: String, candidates: [String], versionArguments: [String]) async -> ToolStatus {
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return ToolStatus(name: name, status: .missing)
        }

        let result = await shell.run(path, arguments: versionArguments)
        let firstLine = result.output.split(separator: "\n").first.map(String.init)
        return ToolStatus(name: name, status: .available, path: path, version: firstLine)
    }
}
