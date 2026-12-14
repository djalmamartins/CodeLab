import Foundation

/// Resultado de um comando externo.
public struct CommandResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public var succeeded: Bool { exitCode == 0 }

    /// Saída e erro juntos, sem linhas vazias nas pontas, para mostrar ao usuário.
    public var combinedOutput: String {
        [stdout, stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

/// Executa programas externos. Existe como protocolo para os testes trocarem por um falso.
public protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String], cwd: URL?, input: Data?) async throws -> CommandResult
}

extension CommandRunning {
    public func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        try await run(executable, arguments, cwd: nil, input: nil)
    }
}

public struct ProcessRunner: CommandRunning {
    public init() {}

    /// Pastas onde ferramentas costumam estar no Mac. Apps abertos pelo Finder não herdam o PATH do Terminal.
    public static var searchPaths: [String] {
        let home = NSHomeDirectory()
        return [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/Applications/Docker.app/Contents/Resources/bin",
            "\(home)/.docker/bin",
            "\(home)/.orbstack/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
    }

    /// Caminho completo de uma ferramenta, ou nil quando não está instalada.
    public static func locate(_ name: String) -> String? {
        let fm = FileManager.default
        let fromPath = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        for dir in searchPaths + fromPath {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    public func run(_ executable: String, _ arguments: [String], cwd: URL?, input: Data?) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try Self.runBlocking(executable, arguments, cwd: cwd, input: input))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Lê stdout e stderr enquanto o processo roda. Esperar o fim antes de ler trava
    /// quando a saída passa do buffer do pipe (~64 KB); esse era um dos defeitos da v1.
    static func runBlocking(_ executable: String, _ arguments: [String], cwd: URL?, input: Data?) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = cwd }

        var environment = ProcessInfo.processInfo.environment
        let existing = environment["PATH"].map { [$0] } ?? []
        environment["PATH"] = (searchPaths + existing).joined(separator: ":")
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        let stdinPipe: Pipe? = input == nil ? nil : Pipe()
        if let stdinPipe { process.standardInput = stdinPipe } else { process.standardInput = FileHandle.nullDevice }

        do {
            try process.run()
        } catch {
            throw CodeLabError.commandFailed("Não foi possível executar \(executable): \(error.localizedDescription)")
        }

        let collected = Collected()
        let group = DispatchGroup()
        let outHandle = stdoutPipe.fileHandleForReading
        let errHandle = stderrPipe.fileHandleForReading
        group.enter()
        DispatchQueue.global().async {
            collected.setStdout(outHandle.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            collected.setStderr(errHandle.readDataToEndOfFile())
            group.leave()
        }
        if let input, let stdinPipe {
            let writer = stdinPipe.fileHandleForWriting
            writer.write(input)
            try? writer.close()
        }

        process.waitUntilExit()
        group.wait()

        return CommandResult(
            exitCode: process.terminationStatus,
            stdout: String(decoding: collected.stdout, as: UTF8.self),
            stderr: String(decoding: collected.stderr, as: UTF8.self)
        )
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    func setStdout(_ data: Data) { lock.lock(); out = data; lock.unlock() }
    func setStderr(_ data: Data) { lock.lock(); err = data; lock.unlock() }
    var stdout: Data { lock.lock(); defer { lock.unlock() }; return out }
    var stderr: Data { lock.lock(); defer { lock.unlock() }; return err }
}
