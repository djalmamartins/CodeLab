import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                WelcomeBanner()
                ServiceStrip()

                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        RecentProjectsCard()
                        TemplatesCard()
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 16) {
                        SystemHealthCard()
                        QuickActionsCard()
                    }
                    .frame(width: 300)
                }
            }
            .padding(18)
        }
        .background(Color.codeLabBackground)
        .overlay {
            if appState.isScanning && appState.environmentReport.tools.isEmpty {
                ProgressView("Scanning environment…")
                    .padding(22)
                    .codeLabCard()
            }
        }
    }
}

private struct WelcomeBanner: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Welcome to Code")
                    Text("Lab")
                        .foregroundStyle(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                    Text("👋")
                }
                .font(.system(size: 28, weight: .bold, design: .rounded))

                Text("Your local development environment, organized, fast and secure.")
                    .foregroundStyle(.white.opacity(0.78))

                HStack(spacing: 10) {
                    Button { appState.selectedSection = .projects } label: {
                        Label("New Project", systemImage: "plus")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())

                    Button { appState.selectedSection = .projects } label: {
                        Label("Import Project", systemImage: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 15).padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.13)))
                }
                .padding(.top, 4)
            }

            Spacer()

            ZStack {
                Circle().fill(Color.codeLabBlue.opacity(0.16)).frame(width: 150, height: 150)
                Circle().fill(Color.codeLabPurple.opacity(0.22)).frame(width: 110, height: 110).offset(x: -22, y: 10)
                CodeLabMark(size: 100)
                    .rotationEffect(.degrees(-4))
            }
            .padding(.trailing, 30)
        }
        .padding(.horizontal, 28)
        .frame(minHeight: 155)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.06, green: 0.18, blue: 0.55),
                        Color.codeLabPurple.opacity(0.75),
                        Color(red: 0.03, green: 0.35, blue: 0.65)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.12))
        )
        .shadow(color: Color.codeLabPurple.opacity(0.12), radius: 22, y: 8)
    }
}

private struct ServiceStrip: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 12) {
            ServiceCard(name: "Apache", subtitle: "Ports 80, 443", icon: "globe", tint: .codeLabOrange, tool: tool("Apache"))
            ServiceCard(name: "MariaDB", subtitle: "Port 3306", icon: "cylinder.fill", tint: .blue, tool: tool("MariaDB"))
            ServiceCard(name: "PHP", subtitle: "CLI & Modules", icon: "chevron.left.forwardslash.chevron.right", tint: .codeLabPurple, tool: tool("PHP"))
            ServiceCard(name: "HTTPS", subtitle: "SSL/TLS", icon: "shield.lefthalf.filled", tint: .green, tool: tool("mkcert"))
            ServiceCard(name: "DNS", subtitle: "*.lab → 127.0.0.1", icon: "point.3.connected.trianglepath.dotted", tint: .orange, tool: tool("dnsmasq"))
        }
    }

    private func tool(_ name: String) -> ToolStatus? {
        appState.environmentReport.tools.first { $0.name == name }
    }
}

private struct ServiceCard: View {
    let name: String
    let subtitle: String
    let icon: String
    let tint: Color
    let tool: ToolStatus?

    private var available: Bool { tool?.status == .available }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(tint.opacity(0.18)).frame(width: 40, height: 40)
                    Image(systemName: icon).foregroundStyle(tint).font(.system(size: 17, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 13, weight: .bold))
                    HStack(spacing: 5) {
                        Circle().fill(available ? Color.codeLabGreen : Color.secondary).frame(width: 6, height: 6)
                        Text(statusText)
                            .foregroundStyle(available ? Color.codeLabGreen : Color.secondary)
                    }
                    .font(.system(size: 10, weight: .semibold))
                }
            }
            Text(tool?.version ?? subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack {
                Spacer()
                Image(systemName: available ? "checkmark.circle.fill" : "minus.circle")
                    .foregroundStyle(available ? Color.codeLabGreen : Color.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 125, alignment: .leading)
        .codeLabCard()
    }

    private var statusText: String {
        if name == "PHP", let version = tool?.version { return shortVersion(version) }
        return available ? "Detected" : "Not detected"
    }

    private func shortVersion(_ value: String) -> String {
        let parts = value.split(separator: " ")
        if let index = parts.firstIndex(of: "PHP"), parts.indices.contains(index + 1) { return String(parts[index + 1]) }
        return "Available"
    }
}

private struct RecentProjectsCard: View {
    @EnvironmentObject private var appState: AppState

    private var projects: [LocalProject] {
        let filtered = appState.searchText.isEmpty ? appState.projects : appState.projects.filter { $0.name.localizedCaseInsensitiveContains(appState.searchText) }
        return Array(filtered.prefix(6))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Recent Projects").font(.headline)
                Spacer()
                Button {
                    appState.refreshProjects()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Button("View all") { appState.selectedSection = .projects }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            if projects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("No projects detected").font(.headline)
                    Text("Create or import a project in \(appState.projectsRoot).")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("New Project") { appState.selectedSection = .projects }
                        .buttonStyle(CodeLabGradientButtonStyle())
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(projects) { project in
                    ProjectRow(project: project)
                    if project.id != projects.last?.id { Divider().overlay(Color.white.opacity(0.06)) }
                }
            }
        }
        .codeLabCard()
    }
}

private struct ProjectRow: View {
    @EnvironmentObject private var appState: AppState
    let project: LocalProject

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(project.managementStatus == .managed ? Color.codeLabGreen : Color.orange).frame(width: 8, height: 8)
            ProjectIcon(project: project)
            VStack(alignment: .leading, spacing: 3) {
                Text(project.name).font(.system(size: 13, weight: .bold))
                Text("https://\(project.domain)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 0.55, green: 0.42, blue: 1.0))
                Text(project.rootPath).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            HStack(spacing: 7) {
                Image(systemName: "cylinder.fill").foregroundStyle(Color.codeLabGreen)
                Text(project.databaseName).font(.caption)
            }
            .frame(width: 140, alignment: .leading)
            Button {
                Task { await appState.adoptProject(project) }
            } label: {
                Text(
                    appState.adoptingProjectID == project.id
                    ? (project.managementStatus == .managed ? "Repairing…" : "Integrating…")
                    : (project.managementStatus == .managed ? "Repair" : "Integrate")
                )
                .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .disabled(appState.adoptingProjectID != nil)
            Button { openURL("https://\(project.domain)") } label: {
                Image(systemName: "play.fill")
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.codeLabPurple, in: Circle())
            }
            .buttonStyle(.plain)
            Button { openPath(project.rootPath) } label: {
                Image(systemName: "folder")
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.055), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func openURL(_ value: String) {
        #if canImport(AppKit)
        if let url = URL(string: value) { NSWorkspace.shared.open(url) }
        #endif
    }

    private func openPath(_ path: String) {
        #if canImport(AppKit)
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
        #endif
    }
}


private struct ProjectIcon: View {
    let project: LocalProject

    var body: some View {
        Group {
            #if canImport(AppKit)
            if let path = project.faviconPath, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(7)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .frame(width: 42, height: 42)
        .background(Color.codeLabPurple.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var fallback: some View {
        Text(String(project.name.prefix(1)).uppercased())
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(Color.codeLabBlue)
    }
}

private struct SystemHealthCard: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            cardHeader("System Health", action: "Run") { Task { await appState.refreshEnvironment() } }
            VStack(spacing: 9) {
                HealthRow(name: "XAMPP", value: appState.environmentReport.xamppRoot == nil ? "Missing" : "Installed", ok: appState.environmentReport.xamppRoot != nil)
                ForEach(appState.environmentReport.tools) { tool in
                    HealthRow(name: tool.name, value: healthValue(tool), ok: tool.status == .available)
                }
                HealthRow(name: "Domain", value: ".lab", ok: true)
                HealthRow(name: "Database suffix", value: "_db", ok: true)
            }
            .padding(14)
        }
        .codeLabCard()
    }

    private func healthValue(_ tool: ToolStatus) -> String {
        guard tool.status == .available else { return "Missing" }
        if tool.name == "PHP", let version = tool.version {
            return version.replacingOccurrences(of: "PHP ", with: "").split(separator: " ").first.map(String.init) ?? "Available"
        }
        return "Installed"
    }
}

private struct HealthRow: View {
    let name: String
    let value: String
    let ok: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Color.codeLabGreen : Color.orange)
                .font(.system(size: 12))
            Text(name).font(.system(size: 11))
            Spacer()
            Text(value).font(.system(size: 11, weight: .medium)).foregroundStyle(ok ? Color.codeLabGreen : Color.orange)
        }
    }
}

private struct QuickActionsCard: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            cardHeader("Quick Actions", action: nil, actionHandler: {})
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                action("New Project", "plus", .codeLabPurple) { appState.selectedSection = .projects }
                action("Import", "square.and.arrow.down", .codeLabBlue) { appState.selectedSection = .projects }
                action("Database", "cylinder.fill", .codeLabGreen) { appState.selectedSection = .databases }
                action("Terminal", "terminal", .white) { appState.selectedSection = .terminal }
                action("VS Code", "chevron.left.forwardslash.chevron.right", .codeLabBlue) { appState.selectedSection = .vscode }
                action("Restart XAMPP", "arrow.clockwise.circle", .codeLabOrange) {
                    Task { await appState.restartXAMPP() }
                }
                action("Logs", "doc.text", .white) { appState.selectedSection = .logs }
            }
            .padding(12)
        }
        .codeLabCard()
    }

    private func action(_ title: String, _ icon: String, _ tint: Color, handler: @escaping () -> Void) -> some View {
        Button(action: handler) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

private struct TemplatesCard: View {
    @EnvironmentObject private var appState: AppState

    private let templates: [(String, String, String, Color)] = [
        ("Empty Project", "Basic structure", "folder.fill", .codeLabBlue),
        ("Basic PHP", "PHP + Composer", "chevron.left.forwardslash.chevron.right", .codeLabPurple),
        ("Organic UI", "Site with Organic", "leaf.fill", .green),
        ("MovesOS", "Complete system", "shippingbox.fill", .purple),
        ("PHP API", "REST API", "curlybraces.square.fill", .blue)
    ]

    var body: some View {
        VStack(spacing: 0) {
            cardHeader("Templates", action: "View all") { appState.selectedSection = .templates }
            HStack(spacing: 9) {
                ForEach(Array(templates.enumerated()), id: \.offset) { _, item in
                    Button { appState.selectedSection = .projects } label: {
                        HStack(spacing: 9) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9).fill(item.3.opacity(0.18)).frame(width: 34, height: 34)
                                Image(systemName: item.2).foregroundStyle(item.3)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                                Text(item.1).font(.system(size: 8)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .codeLabCard()
    }
}

@ViewBuilder
private func cardHeader(_ title: String, action: String?, actionHandler: @escaping () -> Void) -> some View {
    HStack {
        Text(title).font(.system(size: 14, weight: .bold))
        Spacer()
        if let action {
            Button(action, action: actionHandler)
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
    .padding(.horizontal, 15)
    .frame(height: 44)
    .background(Color.white.opacity(0.018))
}
