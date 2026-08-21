import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct SetupWizardView: View {
    @EnvironmentObject private var appState: AppState
    @State private var step = 0

    @AppStorage(CodeLabPreferences.Key.localDomainSuffix)
    private var localDomainSuffix = ".lab"

    @AppStorage(CodeLabPreferences.Key.databaseSuffix)
    private var databaseSuffix = "_db"

    @AppStorage(CodeLabPreferences.Key.httpsByDefault)
    private var httpsByDefault = true

    @AppStorage(CodeLabPreferences.Key.gitByDefault)
    private var gitByDefault = true

    @AppStorage(CodeLabPreferences.Key.defaultTemplate)
    private var defaultTemplate = ProjectTemplateKind.php.rawValue

    private let totalSteps = 4

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider().overlay(Color.white.opacity(0.07))

            Group {
                switch step {
                case 0: welcomeStep
                case 1: environmentStep
                case 2: defaultsStep
                default: finishStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(Color.white.opacity(0.07))

            footer
        }
        .frame(width: 780, height: 610)
        .background(Color.codeLabBackground)
        .task {
            await appState.refreshEnvironment()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            CodeLabMark(size: 38, showsTerminal: false)

            VStack(alignment: .leading, spacing: 3) {
                Text("CodeLab Setup")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text(stepTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Color.codeLabPurple : Color.white.opacity(0.10))
                        .frame(width: index == step ? 28 : 10, height: 6)
                }
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 76)
        .background(Color.codeLabSidebar.opacity(0.72))
    }

    private var welcomeStep: some View {
        VStack(spacing: 22) {
            Spacer()

            CodeLabWordmark()
                .padding(.bottom, 4)

            Text("Prepare your local development environment")
                .font(.system(size: 26, weight: .bold, design: .rounded))

            Text("CodeLab will check your Mac, confirm the tools it needs and apply your default project conventions. Nothing is installed or changed without an explicit action.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 560)

            HStack(spacing: 12) {
                introItem("www", "Canonical .lab URL", "network")
                introItem("HTTPS", "mkcert certificates", "checkmark.shield")
                introItem("_db", "MariaDB convention", "cylinder.fill")
                introItem("Git", "Version control", "point.3.connected.trianglepath.dotted")
            }
            .padding(.top, 6)

            Spacer()
        }
        .padding(28)
    }

    private var environmentStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Environment Check")
                            .font(.title2.bold())
                        Text("CodeLab checks the tools used by the local .lab workflow.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await appState.refreshEnvironment() }
                    } label: {
                        Label("Scan Again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }

                VStack(spacing: 0) {
                    dependencyRow(
                        "XAMPP",
                        detail: appState.effectiveXAMPPRoot ?? "Not detected",
                        available: appState.effectiveXAMPPRoot != nil,
                        actionTitle: appState.effectiveXAMPPRoot == nil ? "Website" : nil,
                        action: openXAMPPWebsite
                    )

                    dependencyDivider()

                    toolRow("Apache", fallback: "Required by XAMPP")
                    dependencyDivider()
                    toolRow("MariaDB", fallback: "Required by XAMPP")
                    dependencyDivider()
                    toolRow("PHP", fallback: "Required by CodeLab projects")
                    dependencyDivider()

                    dependencyRow(
                        "Homebrew",
                        detail: homebrewPath ?? "Not detected",
                        available: homebrewPath != nil,
                        actionTitle: nil,
                        action: nil
                    )

                    dependencyDivider()

                    dependencyRow(
                        "mkcert",
                        detail: toolDetail("mkcert"),
                        available: toolAvailable("mkcert"),
                        actionTitle: !toolAvailable("mkcert") && homebrewPath != nil ? "Setup in Terminal" : nil,
                        action: { runInTerminal("brew install mkcert && mkcert -install") }
                    )

                    dependencyDivider()

                    dependencyRow(
                        "dnsmasq",
                        detail: toolDetail("dnsmasq"),
                        available: toolAvailable("dnsmasq"),
                        actionTitle: !toolAvailable("dnsmasq") && homebrewPath != nil ? "Install" : nil,
                        action: { runInTerminal("brew install dnsmasq") }
                    )

                    dependencyDivider()
                    toolRow("Git", fallback: "Required for repository features")
                    dependencyDivider()

                    dependencyRow(
                        "Visual Studio Code",
                        detail: vscodeAvailable ? "/Applications/Visual Studio Code.app" : "Not detected",
                        available: vscodeAvailable,
                        actionTitle: nil,
                        action: nil
                    )
                }
                .codeLabCard()

                if toolAvailable("dnsmasq") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(".lab DNS")
                            .font(.headline)
                        Text("If dnsmasq is installed but `.lab` has not been configured yet, CodeLab can open the exact setup command in Terminal. The command is visible and macOS will ask for administrator authorization where required.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button {
                            runInTerminal(dnsmasqSetupCommand)
                        } label: {
                            Label("Configure .lab DNS in Terminal", systemImage: "terminal")
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(16)
                    .codeLabCard()
                }
            }
            .padding(24)
        }
    }

    private var defaultsStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Project Defaults")
                        .font(.title2.bold())
                    Text("These values are stored persistently and used by New Project.")
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        setupField("Domain suffix", text: $localDomainSuffix, placeholder: ".lab")
                        setupField("Database suffix", text: $databaseSuffix, placeholder: "_db")

                        Picker("Default template", selection: $defaultTemplate) {
                            ForEach(ProjectTemplateKind.allCases) { template in
                                Text(template.rawValue).tag(template.rawValue)
                            }
                        }

                        Toggle("HTTPS by default", isOn: $httpsByDefault)
                        Toggle("Initialize Git by default", isOn: $gitByDefault)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .codeLabCard()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Convention")
                            .font(.headline)

                        previewRow("Primary URL", "https://www.organic\(normalizedDomainSuffix)")
                        previewRow("Bare domain", "organic\(normalizedDomainSuffix) → www")
                        previewRow("Database", "organic\(normalizedDatabaseSuffix)")
                        previewRow("Subdomains", "api.organic\(normalizedDomainSuffix)")
                        previewRow("HTTPS", httpsByDefault ? "Enabled" : "Disabled")
                        previewRow("Git", gitByDefault ? "Enabled" : "Disabled")

                        Text("`www` remains the canonical local host. Registered first-level subdomains use the same wildcard certificate.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .codeLabCard()
                }
            }
            .padding(24)
        }
    }

    private var finishStep: some View {
        VStack(spacing: 20) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.codeLabGreen.opacity(0.15))
                    .frame(width: 86, height: 86)

                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color.codeLabGreen)
            }

            Text("CodeLab is ready")
                .font(.system(size: 28, weight: .bold, design: .rounded))

            Text("You can change these settings at any time. The Setup Wizard can also be reopened from Settings.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 500)

            VStack(spacing: 8) {
                finishRow("Environment", environmentSummary)
                finishRow("Canonical URL", "https://www.<project>\(normalizedDomainSuffix)")
                finishRow("Database", "<project>\(normalizedDatabaseSuffix)")
                finishRow("Template", defaultTemplate)
            }
            .padding(18)
            .frame(width: 480)
            .codeLabCard()

            Spacer()
        }
        .padding(24)
    }

    private var footer: some View {
        HStack {
            if step > 0 {
                Button("Back") {
                    step -= 1
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if step < totalSteps - 1 {
                Button {
                    step += 1
                } label: {
                    Label("Continue", systemImage: "arrow.right")
                }
                .buttonStyle(CodeLabGradientButtonStyle())
            } else {
                Button {
                    if let template = ProjectTemplateKind(rawValue: defaultTemplate) {
                        appState.selectedTemplate = template
                    }
                    appState.completeSetupWizard()
                    Task { await appState.refreshEnvironment() }
                } label: {
                    Label("Start CodeLab", systemImage: "checkmark")
                }
                .buttonStyle(CodeLabGradientButtonStyle())
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 70)
        .background(Color.codeLabSidebar.opacity(0.55))
    }

    private var stepTitle: String {
        switch step {
        case 0: "Welcome"
        case 1: "Environment"
        case 2: "Defaults"
        default: "Finish"
        }
    }

    private var homebrewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var vscodeAvailable: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Visual Studio Code.app")
    }

    private var environmentSummary: String {
        let required = ["PHP", "Apache", "MariaDB", "mkcert", "dnsmasq", "Git"]
        let count = required.filter { toolAvailable($0) }.count
        return "\(count)/\(required.count) tools detected"
    }

    private var normalizedDomainSuffix: String {
        let value = localDomainSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return ".lab" }
        return value.hasPrefix(".") ? value : ".\(value)"
    }

    private var normalizedDatabaseSuffix: String {
        let value = databaseSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "_db" }
        return value.hasPrefix("_") ? value : "_\(value)"
    }

    private var dnsmasqSetupCommand: String {
        let config = homebrewPath?.hasPrefix("/opt/homebrew") == true
            ? "/opt/homebrew/etc/dnsmasq.conf"
            : "/usr/local/etc/dnsmasq.conf"

        return """
        grep -Fq 'address=/.lab/127.0.0.1' \(shellQuote(config)) || echo 'address=/.lab/127.0.0.1' | sudo tee -a \(shellQuote(config))
        sudo mkdir -p /etc/resolver
        echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/lab
        sudo brew services restart dnsmasq
        """
    }

    private func toolAvailable(_ name: String) -> Bool {
        appState.toolStatus(named: name)?.status == .available
    }

    private func toolDetail(_ name: String) -> String {
        guard let tool = appState.toolStatus(named: name) else { return "Not detected" }
        return tool.version ?? tool.path ?? (tool.status == .available ? "Available" : "Missing")
    }

    private func toolRow(_ name: String, fallback: String) -> some View {
        let available = toolAvailable(name)
        return dependencyRow(
            name,
            detail: available ? toolDetail(name) : fallback,
            available: available,
            actionTitle: nil,
            action: nil
        )
    }

    private func dependencyRow(
        _ title: String,
        detail: String,
        available: Bool,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: available ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(available ? Color.codeLabGreen : Color.orange)
                .font(.system(size: 16))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 52)
    }

    private func dependencyDivider() -> some View {
        Divider()
            .overlay(Color.white.opacity(0.05))
            .padding(.leading, 42)
    }

    private func introItem(_ value: String, _ title: String, _ icon: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(Color.codeLabPurple)
                .font(.system(size: 18, weight: .semibold))
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(width: 130, height: 104)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setupField(
        _ title: String,
        text: Binding<String>,
        placeholder: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .padding(10)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func previewRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }

    private func finishRow(_ title: String, _ value: String) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.codeLabGreen)
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.caption)
    }

    private func openXAMPPWebsite() {
        #if canImport(AppKit)
        if let url = URL(string: "https://www.apachefriends.org/") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func runInTerminal(_ command: String) {
        #if canImport(AppKit)
        let escapedCommand = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "; ")

        let script = """
        tell application "Terminal"
            activate
            do script "\(escapedCommand)"
        end tell
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
        #endif
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
