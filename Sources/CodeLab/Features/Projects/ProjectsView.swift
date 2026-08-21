import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct ProjectsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var projectName = ""
    @State private var preview: LocalProject?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Projects").font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Create, import and manage local .lab projects.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { projectName = ""; preview = nil } label: { Label("New Project", systemImage: "plus") }
                        .buttonStyle(CodeLabGradientButtonStyle())
                }

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("New Project").font(.headline)
                            Spacer()
                            Picker("Template", selection: $appState.selectedTemplate) {
                                ForEach(ProjectTemplateKind.allCases) { template in
                                    Text(template.rawValue).tag(template)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }
                        TextField("Project name", text: $projectName)
                            .textFieldStyle(.plain)
                            .padding(11)
                            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                            .onChange(of: projectName) { newValue in
                                preview = ProjectName.isValid(newValue) ? LocalProject.defaults(name: newValue, basePath: appState.projectsRoot) : nil
                            }

                        if let preview {
                            previewRow("Domain", "https://\(preview.domain)", "globe")
                            previewRow("Database", preview.databaseName, "cylinder.fill")
                            previewRow("Path", preview.rootPath, "folder")
                            previewRow("Document Root", preview.documentRoot, "doc")
                            previewRow("HTTPS", preview.httpsEnabled ? "Enabled" : "Disabled", "lock.shield")
                            previewRow("Git", preview.gitEnabled ? "Enabled" : "Disabled", "point.3.connected.trianglepath.dotted")
                            previewRow("Template", appState.selectedTemplate.rawValue, "shippingbox")

                            Button {
                                Task {
                                    let created = await appState.createProject(preview, template: appState.selectedTemplate)
                                    if created {
                                        projectName = ""
                                        self.preview = nil
                                    }
                                }
                            } label: {
                                if appState.isCreatingProject {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text(appState.projectCreationStep?.rawValue ?? "Creating…")
                                    }
                                } else {
                                    Label("Create Project", systemImage: "hammer.fill")
                                }
                            }
                            .buttonStyle(CodeLabGradientButtonStyle())
                            .disabled(appState.isCreatingProject)

                            if let message = appState.projectCreationMessage {
                                Text(message)
                                    .font(.caption2)
                                    .foregroundStyle(appState.projectCreationIsError ? Color.red : Color.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text("Creates folder, database, Git, HTTPS certificate and Apache VirtualHost.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Use letters, numbers, dashes or underscores. Example: organic")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(18)
                    .frame(width: 380, alignment: .topLeading)
                    .codeLabCard()

                    VStack(spacing: 0) {
                        HStack {
                            Text("Detected Projects").font(.headline)
                            Spacer()
                            Button {
                                appState.refreshProjects()
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            Text("\(appState.projects.count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        .padding(16)

                        Divider().overlay(Color.white.opacity(0.06))

                        if appState.projects.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "folder").font(.system(size: 32)).foregroundStyle(.secondary)
                                Text("No projects detected")
                                Text(appState.projectsRoot).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 260)
                        } else {
                            ForEach(appState.projects) { project in
                                HStack(spacing: 12) {
                                    ProjectListIcon(project: project)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 7) {
                                            Text(project.name).fontWeight(.semibold)
                                            Text(project.managementStatus == .managed ? "Managed" : "Detected")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(project.managementStatus == .managed ? Color.codeLabGreen : Color.orange)
                                        }
                                        Text("https://\(project.domain)").font(.caption).foregroundStyle(Color.codeLabPurple)
                                    }
                                    Spacer()
                                    Text(project.databaseName).font(.caption).foregroundStyle(.secondary)
                                    Button {
                                        Task { await appState.adoptProject(project) }
                                    } label: {
                                        Label(
                                            appState.adoptingProjectID == project.id
                                            ? (project.managementStatus == .managed ? "Repairing…" : "Integrating…")
                                            : (project.managementStatus == .managed ? "Repair" : "Integrate"),
                                            systemImage: project.managementStatus == .managed ? "wrench.and.screwdriver" : "wand.and.stars"
                                        )
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(appState.adoptingProjectID != nil)

                                    Button {
                                        Task { await appState.initializeGit(project) }
                                    } label: {
                                        Label(
                                            appState.gitActionProjectID == project.id ? "Git…" : "Git",
                                            systemImage: "point.3.connected.trianglepath.dotted"
                                        )
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(appState.gitActionProjectID != nil)

                                    Button {
                                        Task { await appState.runDoctor(project) }
                                    } label: {
                                        Label(
                                            appState.doctorProjectID == project.id ? "Checking…" : "Doctor",
                                            systemImage: "stethoscope"
                                        )
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(appState.doctorProjectID != nil)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                Divider().overlay(Color.white.opacity(0.05))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .codeLabCard()
                }


                if let report = appState.doctorReport {
                    ProjectDoctorCard(report: report)
                }

                if let message = appState.adoptionMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                if let message = appState.serviceActionMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
    }

    private func previewRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
        }
        .font(.caption)
    }
}


private struct ProjectListIcon: View {
    let project: LocalProject

    var body: some View {
        Group {
            #if canImport(AppKit)
            if let path = project.faviconPath, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image).resizable().scaledToFit().padding(5)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .frame(width: 34, height: 34)
        .background(Color.codeLabPurple.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var fallback: some View {
        Text(String(project.name.prefix(1)).uppercased())
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .foregroundStyle(Color.codeLabBlue)
    }
}


private struct ProjectDoctorCard: View {
    @EnvironmentObject private var appState: AppState
    let report: ProjectDoctorReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Project Doctor — \(report.project.name)")
                        .font(.headline)
                    Text("\(report.passedCount)/\(report.checks.count) checks passed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(report.issueCount == 0 ? "Healthy" : "\(report.issueCount) issue\(report.issueCount == 1 ? "" : "s")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(report.issueCount == 0 ? Color.codeLabGreen : Color.orange)

                if report.issueCount > 0 {
                    Button {
                        Task {
                            await appState.adoptProject(report.project)
                            await appState.runDoctor(report.project)
                        }
                    } label: {
                        Label("Repair Everything", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                    .disabled(appState.adoptingProjectID != nil || appState.doctorProjectID != nil)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(report.checks) { check in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: symbol(check.status))
                            .foregroundStyle(tint(check.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.name)
                                .font(.caption.weight(.semibold))
                            Text(check.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
        .padding(18)
        .codeLabCard()
    }

    private func symbol(_ status: DoctorCheckStatus) -> String {
        switch status {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    private func tint(_ status: DoctorCheckStatus) -> Color {
        switch status {
        case .passed: Color.codeLabGreen
        case .warning: .orange
        case .failed: .red
        }
    }
}
