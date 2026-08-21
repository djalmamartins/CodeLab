import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                WelcomeBanner()
                SummaryStrip()

                HStack(alignment: .top, spacing: 18) {
                    RecentProjectsCard()
                        .frame(maxWidth: .infinity)

                    VStack(spacing: 18) {
                        EnvironmentStatusCard()
                        QuickToolsCard()
                    }
                    .frame(width: 360)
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
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Text("Welcome to Code")
                    Text("Lab")
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.codeLabPurple, .codeLabBlue],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    Text("👋")
                }
                .font(.system(size: 29, weight: .bold, design: .rounded))

                Text("Your local development environment, organized, fast and secure.")
                    .foregroundStyle(.white.opacity(0.78))

                HStack(spacing: 10) {
                    Button {
                        appState.selectedSection = .projects
                    } label: {
                        Label("New Project", systemImage: "plus")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())

                    Button {
                        appState.selectedSection = .projects
                    } label: {
                        Label("Import Project", systemImage: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 15)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(Color.white.opacity(0.13))
                    )
                }
                .padding(.top, 3)
            }

            Spacer()

            ZStack {
                Circle()
                    .fill(Color.codeLabBlue.opacity(0.17))
                    .frame(width: 145, height: 145)

                Circle()
                    .fill(Color.codeLabPurple.opacity(0.20))
                    .frame(width: 112, height: 112)
                    .offset(x: -18, y: 8)

                CodeLabMark(size: 96)
            }
            .padding(.trailing, 26)
        }
        .padding(.horizontal, 28)
        .frame(minHeight: 150)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.06, green: 0.18, blue: 0.55),
                        Color.codeLabPurple.opacity(0.74),
                        Color(red: 0.03, green: 0.30, blue: 0.62)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.30)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color.white.opacity(0.10))
        )
    }
}

private struct SummaryStrip: View {
    @EnvironmentObject private var appState: AppState

    private var configuredDomains: Int {
        appState.projects.reduce(0) { total, project in
            total + 1 + project.subdomains.count
        }
    }

    private var validCertificates: Int {
        appState.projectCertificates.filter {
            $0.certificateExists && $0.keyExists
        }.count
    }

    private var runningServices: Int {
        appState.runtimeStatuses.filter(\.running).count
    }

    var body: some View {
        HStack(spacing: 12) {
            summary(
                "Projects",
                value: "\(appState.projects.count)",
                subtitle: "Active projects",
                icon: "folder",
                tint: .codeLabPurple,
                section: .projects
            )

            summary(
                "Databases",
                value: "\(appState.databases.filter { !$0.isSystem }.count)",
                subtitle: "Project databases",
                icon: "cylinder.fill",
                tint: .codeLabGreen,
                section: .databases
            )

            summary(
                "Domains",
                value: "\(configuredDomains)",
                subtitle: "Configured hosts",
                icon: "globe",
                tint: .codeLabBlue,
                section: .domains
            )

            statusSummary(
                "Runtime",
                value: "\(runningServices) / \(RuntimeService.allCases.count)",
                subtitle: runningServices == RuntimeService.allCases.count ? "Apache + MariaDB online" : "Check environment",
                icon: "server.rack",
                tint: runningServices == RuntimeService.allCases.count ? .codeLabGreen : .orange
            )

            summary(
                "SSL Certificates",
                value: "\(validCertificates)",
                subtitle: "Valid files",
                icon: "checkmark.shield",
                tint: .codeLabPurple,
                section: .certificates
            )
        }
        .task {
            await appState.refreshDatabases()
            await appState.refreshCertificates()
            await appState.refreshRuntimeStatuses()
        }
    }

    private func statusSummary(
        _ title: String,
        value: String,
        subtitle: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
            }

            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
        .codeLabCard()
    }

    private func summary(
        _ title: String,
        value: String,
        subtitle: String,
        icon: String,
        tint: Color,
        section: SidebarSection
    ) -> some View {
        Button {
            appState.selectedSection = section
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
            .codeLabCard()
        }
        .buttonStyle(.plain)
    }
}

private struct RecentProjectsCard: View {
    @EnvironmentObject private var appState: AppState

    private var projects: [LocalProject] {
        let filtered = appState.searchText.isEmpty
            ? appState.projects
            : appState.projects.filter {
                $0.name.localizedCaseInsensitiveContains(appState.searchText)
                || $0.primaryDomain.localizedCaseInsensitiveContains(appState.searchText)
            }
        return Array(filtered.prefix(6))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Recent Projects", systemImage: "folder")
                    .font(.headline)

                Spacer()

                Button("View All") {
                    appState.selectedSection = .projects
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            Divider().overlay(Color.white.opacity(0.06))

            if projects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)

                    Text("No projects detected")
                        .font(.headline)

                    Text("Create or import a project in \(appState.projectsRoot).")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("New Project") {
                        appState.selectedSection = .projects
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                }
                .frame(maxWidth: .infinity, minHeight: 250)
            } else {
                ForEach(projects) { project in
                    ProjectRow(project: project)
                    if project.id != projects.last?.id {
                        Divider()
                            .overlay(Color.white.opacity(0.05))
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .codeLabCard()
    }
}

private struct ProjectRow: View {
    let project: LocalProject

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(project.managementStatus == .managed ? Color.codeLabBlue : Color.orange)
                .frame(width: 6, height: 6)

            ProjectIcon(project: project)

            VStack(alignment: .leading, spacing: 3) {
                Text(project.name)
                    .font(.system(size: 12, weight: .semibold))

                Text(project.rootPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Label(project.databaseName, systemImage: "cylinder.fill")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 150, alignment: .leading)

            Spacer()

            Text(project.primaryDomain)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if project.networkEnabled, let port = project.networkPort {
                Text("LAN :\(port)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.codeLabBlue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.codeLabBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }

            Text(project.httpsEnabled ? "HTTPS" : "HTTP")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(project.httpsEnabled ? Color.codeLabGreen : Color.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    (project.httpsEnabled ? Color.codeLabGreen : Color.orange)
                        .opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 6)
                )

            Button {
                revealProjectFolder()
            } label: {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Show project folder in Finder")

            Button {
                openURL(project.primaryURL)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Open project in browser")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
    }

    private func revealProjectFolder() {
        #if canImport(AppKit)
        NSWorkspace.shared.selectFile(
            nil,
            inFileViewerRootedAtPath: project.rootPath
        )
        #endif
    }

    private func openURL(_ value: String) {
        #if canImport(AppKit)
        if let url = URL(string: value) {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

private struct ProjectIcon: View {
    let project: LocalProject

    var body: some View {
        Group {
            #if canImport(AppKit)
            if let path = project.faviconPath,
               let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(5)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .frame(width: 32, height: 32)
        .background(Color.codeLabPurple.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var fallback: some View {
        Text(String(project.name.prefix(1)).uppercased())
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(Color.codeLabBlue)
    }
}

private struct EnvironmentStatusCard: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Environment Status", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.headline)

                Spacer()

                Button {
                    Task {
                        await appState.refreshEnvironment()
                        await appState.refreshRuntimeStatuses()
                    }
                } label: {
                    Text("Check All")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            Divider().overlay(Color.white.opacity(0.06))

            VStack(spacing: 0) {
                runtimeRow(.apache)
                divider()

                runtimeRow(.mariaDB)
                divider()

                let php = tool("PHP")
                row(
                    "PHP",
                    detail: php?.version ?? "CLI",
                    icon: "chevron.left.forwardslash.chevron.right",
                    ok: php?.status == .available,
                    value: php?.status == .available ? "Running" : "Missing"
                )

                divider()

                let dns = tool("dnsmasq")
                row(
                    "DNS (dnsmasq)",
                    detail: "Local .lab resolver",
                    icon: "network",
                    ok: dns?.status == .available,
                    value: dns?.status == .available ? "Running" : "Missing"
                )

                divider()

                let mkcert = tool("mkcert")
                row(
                    "HTTPS (mkcert)",
                    detail: "Local certificate authority",
                    icon: "checkmark.shield",
                    ok: mkcert?.status == .available,
                    value: mkcert?.status == .available ? "Ready" : "Missing"
                )

                divider()

                let git = tool("Git")
                row(
                    "Git",
                    detail: git?.version ?? "Version control",
                    icon: "point.3.connected.trianglepath.dotted",
                    ok: git?.status == .available,
                    value: git?.status == .available ? "Ready" : "Missing"
                )
            }

            Divider().overlay(Color.white.opacity(0.06))

            HStack(spacing: 7) {
                Circle()
                    .fill(appState.isLiveMonitoring ? Color.codeLabGreen : Color.orange)
                    .frame(width: 6, height: 6)

                Text(appState.isLiveMonitoring ? "Live monitoring" : "Monitoring paused")
                    .foregroundStyle(.secondary)

                Spacer()

                Text(
                    appState.runtimeLastUpdatedAt.formatted(
                        date: .omitted,
                        time: .shortened
                    )
                )
            }
            .font(.caption2)
            .padding(.horizontal, 16)
            .frame(height: 42)
        }
        .codeLabCard()
    }

    private func runtimeRow(_ service: RuntimeService) -> some View {
        let status = runtime(service)
        let isRunning = status?.running == true
        return row(
            service.rawValue,
            detail: status?.ports.isEmpty == false
                ? "Ports " + (status?.ports.map(String.init).joined(separator: ", ") ?? "")
                : (service == .apache ? "Web server" : "Database server"),
            icon: service == .apache ? "globe" : "cylinder.fill",
            ok: isRunning,
            value: isRunning ? "Running" : "Stopped"
        )
    }

    private func row(
        _ name: String,
        detail: String,
        icon: String,
        ok: Bool,
        value: String
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .frame(width: 22)
                .foregroundStyle(ok ? Color.codeLabGreen : Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(ok ? Color.codeLabGreen : Color.orange)
                    .frame(width: 6, height: 6)
                Text(value)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ok ? Color.codeLabGreen : Color.orange)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
    }

    private func divider() -> some View {
        Divider()
            .overlay(Color.white.opacity(0.05))
            .padding(.leading, 48)
    }

    private func runtime(_ service: RuntimeService) -> RuntimeServiceStatus? {
        appState.runtimeStatuses.first { $0.service == service }
    }

    private func tool(_ name: String) -> ToolStatus? {
        appState.environmentReport.tools.first {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }
}

private struct EnvironmentMissingBanner: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 34, height: 34)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 4) {
                Text("XAMPP environment not detected")
                    .font(.system(size: 13, weight: .semibold))
                Text("CodeLab needs a valid XAMPP installation to create local domains, certificates and databases. Open Setup Assistant or select the XAMPP root manually in Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                appState.openSetupWizard()
            } label: {
                Label("Setup Assistant", systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(Color.orange.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.18)))
    }
}

private struct QuickToolsCard: View {
    @EnvironmentObject private var appState: AppState

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.yellow)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Quick Tools")
                        .font(.headline)
                    Text("Common developer actions")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            LazyVGrid(columns: columns, spacing: 8) {
                tool("Terminal", "terminal") {
                    appState.selectedSection = .terminal
                }

                tool("VS Code", "chevron.left.forwardslash.chevron.right") {
                    appState.selectedSection = .vscode
                }

                tool("phpMyAdmin", "cylinder.split.1x2") {
                    openPHPMyAdmin()
                }

                tool("Logs", "doc.text") {
                    appState.selectedSection = .logs
                }

                tool("New Project", "folder.badge.plus") {
                    appState.selectedSection = .projects
                }
            }
        }
        .padding(16)
        .codeLabCard()
    }

    private func tool(
        _ title: String,
        _ icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .frame(width: 16)
                    .foregroundStyle(Color.codeLabBlue)

                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                Color.white.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 9)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.white.opacity(0.055))
            )
        }
        .buttonStyle(.plain)
    }

    private func openPHPMyAdmin() {
        #if canImport(AppKit)
        if let url = URL(string: "http://localhost/phpmyadmin/") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
