import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 0) {
            CodeLabSidebar()
                .frame(width: 235)

            VStack(spacing: 0) {
                TopBar()
                Divider().overlay(Color.white.opacity(0.07))
                detailView
            }
            .background(Color.codeLabBackground)
        }
        .background(Color.codeLabBackground)
        .task { await appState.refreshEnvironment() }
    }

    @ViewBuilder
    private var detailView: some View {
        switch appState.selectedSection {
        case .dashboard: DashboardView()
        case .projects: ProjectsView()
        case .databases: DatabasesView()
        case .services: ServicesView()
        case .certificates: CertificatesView()
        case .domains: DomainsView()
        case .templates: TemplatesView()
        case .git: GitView()
        case .diagnostics: DiagnosticsView()
        case .logs: LogsView()
        case .terminal: TerminalView()
        case .vscode: VSCodeView()
        case .settings: SettingsView()
        }
    }
}

private struct CodeLabSidebar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CodeLabWordmark()
                .padding(.horizontal, 18)
                .padding(.top, 22)

            VStack(spacing: 5) {
                ForEach(SidebarSection.allCases) { section in
                    Button {
                        appState.selectedSection = section
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: section.symbol)
                                .frame(width: 22)
                            Text(section.rawValue)
                            Spacer()
                        }
                        .font(.system(size: 13, weight: appState.selectedSection == section ? .semibold : .medium))
                        .foregroundStyle(appState.selectedSection == section ? .white : .white.opacity(0.78))
                        .padding(.horizontal, 13)
                        .frame(height: 42)
                        .background {
                            if appState.selectedSection == section {
                                LinearGradient(colors: [.codeLabPurple.opacity(0.85), .codeLabBlue.opacity(0.45)], startPoint: .leading, endPoint: .trailing)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            EnvironmentBadge()
                .padding(.horizontal, 14)

            HStack(spacing: 8) {
                CodeLabMark(size: 22, showsTerminal: false)
                Text("CodeLab 0.9.0")
                    .font(.caption.weight(.semibold))
                Spacer()
                Circle().fill(Color.codeLabGreen).frame(width: 7, height: 7)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .background(
            LinearGradient(colors: [.codeLabSidebar, Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        )
    }
}

private struct EnvironmentBadge: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Environment")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
            row("Domain", ".lab")
            row("HTTPS", "Enabled", accent: .codeLabGreen)
            row("Database", "_db")
            row("Web Server", appState.environmentReport.xamppRoot == nil ? "Not detected" : "Apache (XAMPP)")
        }
        .padding(14)
        .codeLabCard()
    }

    private func row(_ title: String, _ value: String, accent: Color = .white) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).foregroundStyle(accent).fontWeight(.medium)
        }
        .font(.system(size: 11))
    }
}

fileprivate struct TopBar: View {
    @EnvironmentObject private var appState: AppState

    struct BrowserTab: Identifiable {
        let id: String
        let title: String
        let icon: String
        let section: SidebarSection?
        let action: (() -> Void)?
    }

    private var tabs: [BrowserTab] {
        [
            BrowserTab(id: "new", title: "New Project", icon: "plus", section: nil, action: {
                appState.selectedSection = .projects
            }),
            BrowserTab(id: "projects", title: "Projects", icon: "folder", section: .projects, action: nil),
            BrowserTab(id: "domains", title: "Domains", icon: "network", section: .domains, action: nil),
            BrowserTab(id: "databases", title: "Databases", icon: "cylinder.fill", section: .databases, action: nil),
            BrowserTab(id: "ssl", title: "SSL", icon: "checkmark.shield", section: .certificates, action: nil),
            BrowserTab(id: "git", title: "Git", icon: "point.3.connected.trianglepath.dotted", section: .git, action: nil),
            BrowserTab(id: "doctor", title: "Doctor", icon: "stethoscope", section: .diagnostics, action: nil),
            BrowserTab(id: "terminal", title: "Terminal", icon: "terminal", section: .terminal, action: nil),
            BrowserTab(id: "vscode", title: "VS Code", icon: "chevron.left.forwardslash.chevron.right", section: .vscode, action: nil),
            BrowserTab(id: "logs", title: "Logs", icon: "doc.text", section: .logs, action: nil),
            BrowserTab(id: "services", title: "Services", icon: "server.rack", section: .services, action: nil),
            BrowserTab(id: "phpmyadmin", title: "phpMyAdmin", icon: "safari", section: nil, action: openPHPMyAdmin)
        ]
    }

    var body: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(tabs) { tab in
                        BrowserTabButton(
                            tab: tab,
                            selected: tab.section != nil && tab.section == appState.selectedSection
                        ) {
                            if let section = tab.section {
                                appState.selectedSection = section
                            } else {
                                tab.action?()
                            }
                        }
                    }
                }
                .padding(.leading, 12)
            }

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search projects…", text: $appState.searchText)
                    .textFieldStyle(.plain)

                Text("⌘ K")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(.horizontal, 11)
            .frame(width: 240, height: 34)
            .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.07)))

            Button {
                Task { await appState.refreshEnvironment() }
            } label: {
                Image(systemName: appState.isScanning ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Refresh environment")

            Button {
                appState.selectedSection = .settings
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(appState.selectedSection == .settings ? Color.codeLabPurple : Color.secondary)
        }
        .padding(.horizontal, 8)
        .frame(height: 54)
        .background(
            LinearGradient(
                colors: [Color.codeLabSidebar.opacity(0.96), Color.black.opacity(0.32)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func openPHPMyAdmin() {
        #if canImport(AppKit)
        if let url = URL(string: "http://localhost/phpmyadmin/") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

fileprivate struct BrowserTabButton: View {
    let tab: TopBar.BrowserTab
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11, weight: .semibold))

                Text(tab.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)

                if selected {
                    Circle()
                        .fill(Color.codeLabGreen)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.72))
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.codeLabBackground)
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.025))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.10) : Color.white.opacity(0.035))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct PlaceholderView: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [.codeLabPurple, .codeLabBlue], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(title).font(.title2.bold())
            Text("Module ready for the next CodeLab milestone.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.codeLabBackground)
    }
}
