import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    @AppStorage(CodeLabPreferences.Key.localDomainSuffix)
    private var localDomainSuffix = ".lab"

    @AppStorage(CodeLabPreferences.Key.databaseSuffix)
    private var databaseSuffix = "_db"

    @AppStorage(CodeLabPreferences.Key.httpsByDefault)
    private var httpsByDefault = true

    @AppStorage(CodeLabPreferences.Key.gitByDefault)
    private var gitByDefault = true

    @AppStorage(CodeLabPreferences.Key.projectsRootOverride)
    private var projectsRootOverride = ""

    @AppStorage(CodeLabPreferences.Key.xamppRootOverride)
    private var xamppRootOverride = ""

    @AppStorage(CodeLabPreferences.Key.defaultTemplate)
    private var defaultTemplate = ProjectTemplateKind.php.rawValue

    @AppStorage(CodeLabPreferences.Key.preferredEditor)
    private var preferredEditor = "Visual Studio Code"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Persistent CodeLab defaults used by project creation and local tools.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Defaults") {
                        resetDefaults()
                    }
                    .buttonStyle(.bordered)
                }

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Project Defaults").font(.headline)

                        settingField("Domain suffix", text: $localDomainSuffix, placeholder: ".lab")
                        settingField("Database suffix", text: $databaseSuffix, placeholder: "_db")

                        Picker("Default template", selection: $defaultTemplate) {
                            ForEach(ProjectTemplateKind.allCases) { template in
                                Text(template.rawValue).tag(template.rawValue)
                            }
                        }
                        .onChange(of: defaultTemplate) { newValue in
                            if let template = ProjectTemplateKind(rawValue: newValue) {
                                appState.selectedTemplate = template
                            }
                        }

                        Toggle("HTTPS by default", isOn: $httpsByDefault)
                        Toggle("Initialize Git by default", isOn: $gitByDefault)

                        LabeledContent("Canonical host", value: "www.<project>\(normalizedDomainSuffix)")
                            .font(.caption)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .codeLabCard()

                    VStack(alignment: .leading, spacing: 16) {
                        Text("Development Environment").font(.headline)

                        pathField(
                            "XAMPP root override",
                            text: $xamppRootOverride,
                            placeholder: "/Applications/XAMPP/xamppfiles"
                        )

                        pathField(
                            "Projects root override",
                            text: $projectsRootOverride,
                            placeholder: "Default: XAMPP/htdocs"
                        )

                        Picker("Preferred editor", selection: $preferredEditor) {
                            Text("Visual Studio Code").tag("Visual Studio Code")
                            Text("Xcode").tag("Xcode")
                            Text("Finder").tag("Finder")
                        }

                        Text("Leave path overrides empty to use automatic XAMPP detection and its `htdocs` folder.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .codeLabCard()
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Preview").font(.headline)
                        Spacer()
                        Text("Saved automatically")
                            .font(.caption)
                            .foregroundStyle(Color.codeLabGreen)
                    }

                    LabeledContent("Project", value: "organic")
                    LabeledContent("URL", value: "https://www.organic\(normalizedDomainSuffix)")
                    LabeledContent("Database", value: "organic\(normalizedDatabaseSuffix)")
                    LabeledContent("Template", value: defaultTemplate)
                    LabeledContent("HTTPS", value: httpsByDefault ? "Enabled" : "Disabled")
                    LabeledContent("Git", value: gitByDefault ? "Enabled" : "Disabled")
                    LabeledContent("Projects", value: effectiveProjectsPreview)
                    LabeledContent("XAMPP", value: effectiveXAMPPPreview)
                }
                .padding(18)
                .codeLabCard()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Setup Assistant").font(.headline)
                            Text("Run the environment check again without resetting your saved preferences.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            appState.openSetupWizard()
                        } label: {
                            Label("Open Setup Wizard", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(18)
                .codeLabCard()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        CodeLabMark(size: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("CodeLab").font(.title3.bold())
                            Text(AppRelease.displayVersion)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text("Local development environment manager for macOS + XAMPP.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    Divider().overlay(Color.white.opacity(0.06))
                    LabeledContent("Bundle ID", value: AppRelease.bundleIdentifier).font(.caption)
                    LabeledContent("Minimum macOS", value: AppRelease.minimumMacOS).font(.caption)

                    HStack(spacing: 10) {
                        Button {
                            revealApplicationSupport()
                        } label: {
                            Label("Application Support", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            copyVersion()
                        } label: {
                            Label("Copy Version", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(18)
                .codeLabCard()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Application behavior").font(.headline)
                    Text("These values are stored with macOS UserDefaults. New projects read them when the project preview is created; existing managed projects keep their own `.codelab.json` configuration.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        Task { await appState.refreshEnvironment() }
                    } label: {
                        Label("Apply & Refresh Environment", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                }
                .padding(18)
                .codeLabCard()
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .frame(minWidth: 720, minHeight: 560)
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

    private var effectiveProjectsPreview: String {
        let custom = projectsRootOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? appState.projectsRoot : custom
    }

    private var effectiveXAMPPPreview: String {
        let custom = xamppRootOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return appState.effectiveXAMPPRoot ?? "Not detected"
    }

    private func settingField(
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

    private func pathField(
        _ title: String,
        text: Binding<String>,
        placeholder: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField(placeholder, text: text)
                    .textFieldStyle(.plain)

                Button {
                    selectDirectory(for: text)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.codeLabPurple)
            }
            .padding(10)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func selectDirectory(for binding: Binding<String>) {
        #if canImport(AppKit)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
        #endif
    }

    private func revealApplicationSupport() {
        #if canImport(AppKit)
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeLab", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
        #endif
    }

    private func copyVersion() {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AppRelease.displayVersion, forType: .string)
        #endif
    }

    private func resetDefaults() {
        localDomainSuffix = ".lab"
        databaseSuffix = "_db"
        httpsByDefault = true
        gitByDefault = true
        projectsRootOverride = ""
        xamppRootOverride = ""
        defaultTemplate = ProjectTemplateKind.php.rawValue
        preferredEditor = "Visual Studio Code"
        appState.selectedTemplate = .php
    }
}
