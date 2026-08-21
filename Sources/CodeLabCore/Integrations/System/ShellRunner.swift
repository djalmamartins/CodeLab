import Foundation

struct ShellResult: Sendable {
    let exitCode: Int32
    let output: String
}

struct ShellRunner: Sendable {
    public func run(_ executable: String, arguments: [String] = []) async -> ShellResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    continuation.resume(returning: ShellResult(exitCode: process.terminationStatus, output: String(decoding: data, as: UTF8.self)))
                } catch {
                    continuation.resume(returning: ShellResult(exitCode: -1, output: error.localizedDescription))
                }
            }
        }
    }
}
