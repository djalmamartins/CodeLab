import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct DomainsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedProjectID: UUID?
    @State private var subdomainsText = ""

    private var selectedProject: LocalProject? {
        if let selectedProjectID {
            return appState.projects.first { $0.id == selectedProjectID }
        }
        return appState.projects.first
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
            syncSubdomains()
        }
        .onChange(of: selectedProjectID) { _ in
            syncSubdomains()
        }
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Domains")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text("Canonical www and subdomains")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(appState.projects) { project in
                        Button {
                            selectedProjectID = project.id
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "network")
                                    .foregroundStyle(Color.codeLabPurple)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(project.name)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(project.primaryDomain)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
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
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.name)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Local domain routing")
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Canonical domain").font(.headline)

                        domainRow(
                            title: "Primary",
                            value: project.primaryURL,
                            status: "Canonical",
                            tint: Color.codeLabGreen
                        )

                        domainRow(
                            title: "Bare domain",
                            value: "https://\(project.domain)",
                            status: "Redirects to www",
                            tint: Color.codeLabPurple
                        )

                        Text("CodeLab treats `www` as mandatory. The bare domain exists only to redirect to the canonical www address.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .codeLabCard()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Subdomains").font(.headline)
                        Text("Enter labels separated by commas. Example: api, admin, docs")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextField("api, admin, docs", text: $subdomainsText)
                            .textFieldStyle(.plain)
                            .padding(11)
                            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))

                        if !parsedSubdomains.isEmpty {
                            FlowLikeTags(values: parsedSubdomains.map { "\($0).\(project.domain)" })
                        }

                        HStack {
                            Button {
                                Task {
                                    await appState.updateDomains(project, subdomains: parsedSubdomains)
                                    syncSubdomainsFromLatest(projectName: project.name)
                                }
                            } label: {
                                Label(
                                    appState.domainWorkingProjectID == project.id ? "Applying…" : "Save Domains",
                                    systemImage: "network.badge.shield.half.filled"
                                )
                            }
                            .buttonStyle(CodeLabGradientButtonStyle())
                            .disabled(appState.domainWorkingProjectID != nil)

                            Button {
                                open(project.primaryURL)
                            } label: {
                                Label("Open www", systemImage: "safari")
                            }
                            .buttonStyle(.bordered)
                        }

                        Text("DNS wildcard `.lab` already resolves these hosts to 127.0.0.1. CodeLab registers only the subdomains listed here in the Apache VirtualHost.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .codeLabCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("HTTPS coverage").font(.headline)
                        Text(project.domain)
                        Text(project.primaryDomain)
                        Text("*.\(project.domain)")
                    }
                    .font(.caption.monospaced())
                    .padding(18)
                    .codeLabCard()

                    if let message = appState.domainMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "network")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("No projects detected")
            }
        }
    }

    private var parsedSubdomains: [String] {
        LocalProject.normalizedSubdomains(
            subdomainsText
                .split(separator: ",")
                .map(String.init)
        )
    }

    private func domainRow(title: String, value: String, status: String, tint: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 13, weight: .semibold))
            }
            Spacer()
            Text(status)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
        }
        .padding(10)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
    }

    private func syncSubdomains() {
        subdomainsText = selectedProject?.subdomains.joined(separator: ", ") ?? ""
    }

    private func syncSubdomainsFromLatest(projectName: String) {
        if let latest = appState.projects.first(where: { $0.name == projectName }) {
            subdomainsText = latest.subdomains.joined(separator: ", ")
        }
    }

    private func open(_ value: String) {
        #if canImport(AppKit)
        if let url = URL(string: value) {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

private struct FlowLikeTags: View {
    let values: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(values, id: \.self) { value in
                HStack(spacing: 7) {
                    Image(systemName: "globe")
                        .foregroundStyle(Color.codeLabBlue)
                    Text("https://\(value)")
                        .font(.caption.monospaced())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
