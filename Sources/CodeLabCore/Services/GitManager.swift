import Foundation

public actor GitManager {
    public init() {}

    public func status(path: String) throws -> GitRepositoryStatus {
        guard FileManager.default.fileExists(atPath: "\(path)/.git") else {
            return GitRepositoryStatus(
                projectPath: path,
                branch: "—",
                remote: nil,
                changedFiles: [],
                ahead: 0,
                behind: 0,
                lastCommit: nil,
                isRepository: false
            )
        }

        let branch = try output(["rev-parse", "--abbrev-ref", "HEAD"], cwd: path)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let remoteText = try? output(["remote", "get-url", "origin"], cwd: path)
        let remote = remoteText?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty

        let porcelain = try output(["status", "--porcelain"], cwd: path)
        let changedFiles = porcelain
            .split(whereSeparator: \.isNewline)
            .map(String.init)

        let lastCommitText = try? output(["log", "-1", "--pretty=%h %s"], cwd: path)
        let lastCommit = lastCommitText?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty

        var ahead = 0
        var behind = 0
        if remote != nil {
            if let counts = try? output(["rev-list", "--left-right", "--count", "@{upstream}...HEAD"], cwd: path)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isWhitespace),
               counts.count >= 2 {
                behind = Int(counts[0]) ?? 0
                ahead = Int(counts[1]) ?? 0
            }
        }

        return GitRepositoryStatus(
            projectPath: path,
            branch: branch.isEmpty ? "—" : branch,
            remote: remote,
            changedFiles: changedFiles,
            ahead: ahead,
            behind: behind,
            lastCommit: lastCommit,
            isRepository: true
        )
    }

    public func initialize(path: String) throws {
        guard FileManager.default.fileExists(atPath: path) else {
            throw ProjectEngineError.fileOperationFailed("Project directory not found.")
        }
        if !FileManager.default.fileExists(atPath: "\(path)/.git") {
            _ = try output(["init", "-b", "main"], cwd: path)
        }
    }

    public func commit(path: String, message: String) throws {
        let clean = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw ProjectEngineError.commandFailed("Commit message cannot be empty.")
        }
        try initialize(path: path)
        _ = try output(["add", "."], cwd: path)

        let staged = try output(["diff", "--cached", "--name-only"], cwd: path)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !staged.isEmpty else {
            throw ProjectEngineError.commandFailed("There are no staged changes to commit.")
        }

        _ = try output(["commit", "-m", clean], cwd: path)
    }

    public func setRemote(path: String, url: String) throws {
        let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw ProjectEngineError.commandFailed("Remote URL cannot be empty.")
        }
        try initialize(path: path)

        let existing = (try? output(["remote"], cwd: path)) ?? ""
        if existing.split(whereSeparator: \.isNewline).contains("origin") {
            _ = try output(["remote", "set-url", "origin", clean], cwd: path)
        } else {
            _ = try output(["remote", "add", "origin", clean], cwd: path)
        }
    }

    public func pull(path: String) throws {
        _ = try output(["pull", "--ff-only"], cwd: path)
    }

    public func push(path: String) throws {
        let branch = try output(["rev-parse", "--abbrev-ref", "HEAD"], cwd: path)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if (try? output(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], cwd: path)) == nil {
            _ = try output(["push", "-u", "origin", branch], cwd: path)
        } else {
            _ = try output(["push"], cwd: path)
        }
    }

    public func fetch(path: String) throws {
        _ = try output(["fetch", "--prune"], cwd: path)
    }

    private func gitExecutable() throws -> String {
        let candidates = ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"]
        guard let git = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ProjectEngineError.toolMissing("git")
        }
        return git
    }

    @discardableResult
    private func output(_ arguments: [String], cwd: String) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try gitExecutable())
        p.arguments = arguments
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe

        try p.run()
        p.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""

        guard p.terminationStatus == 0 else {
            throw ProjectEngineError.commandFailed(
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Git command failed: git \(arguments.joined(separator: " "))"
                : text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return text
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
