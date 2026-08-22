import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        GeometryReader { proxy in
            let compactSidebar = proxy.size.width < 1260
            let sidebarWidth: CGFloat = compactSidebar ? 208 : 235

            HStack(spacing: 0) {
                CodeLabSidebar(compact: compactSidebar)
                    .frame(width: sidebarWidth)

                VStack(spacing: 0) {
                    TopBar()
                    Divider().overlay(Color.white.opacity(0.07))
                    detailView
                }
                .background(Color.codeLabBackground)
            }
            .background(Color.codeLabBackground)
        }
        .task {
            await appState.refreshEnvironment()
        }
        .task {
            await appState.runLiveEnvironmentMonitor()
        }
        .sheet(isPresented: $appState.isSetupWizardPresented) {
            SetupWizardView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
        }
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
        case .network: NetworkView()
        case .backups: BackupsView()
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
    let compact: Bool

    private let primarySections: [SidebarSection] = [
        .dashboard, .projects, .domains, .databases,
        .certificates, .git, .terminal, .vscode, .logs
    ]

    private let secondarySections: [SidebarSection] = [
        .backups, .diagnostics, .templates
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CodeLabWordmark(compact: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compact ? 12 : 16)
                .frame(height: 52, alignment: .center)

            VStack(spacing: 5) {
                ForEach(primarySections) { section in
                    sidebarButton(section)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            Spacer(minLength: 12)

            VStack(spacing: 5) {
                ForEach(secondarySections) { section in
                    sidebarButton(section)
                }
            }
            .padding(.horizontal, 12)

            HStack(spacing: 8) {
                Circle().fill(Color.codeLabGreen).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text("System Status")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("CodeLab 1.0.0 RC")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .background(
            LinearGradient(colors: [.codeLabSidebar, Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        )
    }

    private func sidebarButton(_ section: SidebarSection) -> some View {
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
            .frame(height: 40)
            .background {
                if appState.selectedSection == section {
                    LinearGradient(
                        colors: [.codeLabPurple.opacity(0.85), .codeLabBlue.opacity(0.45)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .buttonStyle(.plain)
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

private struct TopBar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: appState.selectedSection.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.codeLabPurple)

                Text(appState.selectedSection.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)

                if appState.selectedSection == .dashboard {
                    Text("Overview")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 20)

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
            .frame(width: 250, height: 34)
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
            .help("Settings")
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(
            LinearGradient(
                colors: [Color.codeLabSidebar.opacity(0.96), Color.black.opacity(0.28)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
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
