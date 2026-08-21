import SwiftUI
import CodeLabCore

struct GitView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedProjectID: UUID?
    @State private var commitMessage = ""
    @State private var remoteURL = ""

    private var selectedProject: LocalProject? {
        if let selectedProjectID {
            return appState.projects.first { $0.id == selectedProjectID }
        }
        return appState.projects.first
    }

    private var status: GitRepositoryStatus? {
        guard let project = selectedProject else { return nil }
        return appState.gitStatuses[project.rootPath]
    }

    var body: some View {
        HStack(spacing: 0) {
            projectList
                .frame(width: 270)

            Divider().overlay(Color.white.opacity(0.07))

            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.codeLabBackground)
        .task {
            if selectedProjectID == nil {
                selectedProjectID = appState.projects.first?.id
            }
            await appState.refreshAllGit()
            syncRemoteField()
        }
        .onChange(of: selectedProjectID) { _ in
            syncRemoteField()
        }
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Git")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Repositories")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await appState.refreshAllGit() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(appState.projects) { project in
                        let repo = appState.gitStatuses[project.rootPath]
                        Button {
                            selectedProjectID = project.id
                            Task { await appState.refreshGit(project) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: repo?.isRepository == true ? "point.3.connected.trianglepath.dotted" : "folder")
                                    .foregroundStyle(repo?.isRepository == true ? Color.codeLabPurple : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(project.name)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(repo?.isRepository == true ? (repo?.branch ?? "—") : "Not initialized")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if repo?.changedFiles.isEmpty == false {
                                    Text("\(repo?.changedFiles.count ?? 0)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.orange)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(
                                selectedProjectID == project.id
                                ? Color.codeLabPurple.opacity(0.16)
                                : Color.white.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.codeLabSidebar.opacity(0.55))
    }

    @ViewBuilder
    private var detail: some View {
        if let project = selectedProject {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.name)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                            Text(project.rootPath)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await appState.refreshGit(project) }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }

                    repositorySummary(project)

                    if status?.isRepository == true {
                        changesCard(project)
                        remoteCard(project)
                    } else {
                        notInitializedCard(project)
                    }

                    if let message = appState.gitMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 38))
                    .foregroundStyle(.secondary)
                Text("No projects detected")
                    .font(.headline)
            }
        }
    }

    private func repositorySummary(_ project: LocalProject) -> some View {
        HStack(spacing: 12) {
            summary("Branch", status?.branch ?? "—", "arrow.triangle.branch")
            summary("Changes", "\(status?.changedFiles.count ?? 0)", "doc.badge.ellipsis")
            summary("Ahead", "\(status?.ahead ?? 0)", "arrow.up")
            summary("Behind", "\(status?.behind ?? 0)", "arrow.down")
        }
    }

    private func summary(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Color.codeLabPurple)
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .codeLabCard()
    }

    private func changesCard(_ project: LocalProject) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Working Tree").font(.headline)
                Spacer()
                if let last = status?.lastCommit {
                    Text(last)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            if status?.changedFiles.isEmpty != false {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.codeLabGreen)
                    Text("Working tree clean")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(status?.changedFiles ?? [], id: \.self) { line in
                    Text(line)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    TextField("Commit message", text: $commitMessage)
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))

                    Button {
                        Task {
                            await appState.gitCommit(project, message: commitMessage)
                            if appState.gitMessage?.hasPrefix("Commit created") == true {
                                commitMessage = ""
                            }
                        }
                    } label: {
                        Label("Commit All", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                    .disabled(commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.gitWorkingProjectID != nil)
                }
            }
        }
        .padding(18)
        .codeLabCard()
    }

    private func remoteCard(_ project: LocalProject) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remote origin").font(.headline)

            HStack {
                TextField("git@github.com:user/repository.git", text: $remoteURL)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))

                Button("Save Remote") {
                    Task { await appState.gitSetRemote(project, url: remoteURL) }
                }
                .buttonStyle(.bordered)
            }

            HStack {
                Button {
                    Task { await appState.gitFetch(project) }
                } label: {
                    Label("Fetch", systemImage: "arrow.clockwise")
                }

                Button {
                    Task { await appState.gitPull(project) }
                } label: {
                    Label("Pull", systemImage: "arrow.down.circle")
                }
                .disabled(status?.remote == nil)

                Button {
                    Task { await appState.gitPush(project) }
                } label: {
                    Label("Push", systemImage: "arrow.up.circle")
                }
                .disabled(status?.remote == nil)
            }
            .buttonStyle(.bordered)

            Text("Authentication is handled by your existing Git/SSH credential setup. CodeLab never stores GitHub passwords or tokens.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .codeLabCard()
    }

    private func notInitializedCard(_ project: LocalProject) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Git is not initialized").font(.headline)
            Text("Use the Projects screen Git action to initialize this project, or create a commit here after modifying files.")
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .codeLabCard()
    }

    private func syncRemoteField() {
        guard let project = selectedProject else {
            remoteURL = ""
            return
        }
        remoteURL = appState.gitStatuses[project.rootPath]?.remote ?? ""
    }
}
