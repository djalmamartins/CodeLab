import SwiftUI
import CodeLabCore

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
        case .templates: TemplatesView()
        case .logs: LogsView()
        case .terminal: TerminalView()
        case .vscode: VSCodeView()
        case .settings: SettingsView()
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
                Text("CodeLab 0.6.0")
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

private struct TopBar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 14) {
            CodeLabWordmark(compact: true)
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search projects…", text: $appState.searchText)
                    .textFieldStyle(.plain)
                Text("⌘ K")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(.horizontal, 12)
            .frame(width: 300, height: 36)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.07)))

            Button { Task { await appState.refreshEnvironment() } } label: {
                Image(systemName: appState.isScanning ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Refresh environment")

            Button { appState.selectedSection = .settings } label: { Image(systemName: "gearshape") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(Color.codeLabSidebar.opacity(0.9))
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
}
