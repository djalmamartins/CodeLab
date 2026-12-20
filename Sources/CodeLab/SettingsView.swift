import AppKit
import CodeLabCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateModel.self) private var updates
    @State private var draft = CodeLabSettings()
    @State private var saved = false
    @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .system

    var body: some View {
        Form {
            Section {
                folderRow("Pasta visível para o Docker", path: $draft.projectsRoot)
                folderRow("Local padrão de novos projetos", path: $draft.defaultParentFolder)
            } footer: {
                if draft.isDefaultParentInsideRoot {
                    Text("Todo projeto precisa estar dentro da pasta visível para o Docker. O padrão é a sua pasta de usuário.")
                        .foregroundStyle(.secondary)
                } else {
                    Label("O local padrão está fora da pasta visível para o Docker. Projetos novos vão para \(draft.projectsRoot) até você corrigir.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                Picker("Aparência", selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .onChange(of: appearance) { _, newValue in newValue.apply() }
            }

            Section {
                Toggle("Procurar atualizações automaticamente", isOn: Binding(
                    get: { updates.autoCheck },
                    set: { updates.autoCheck = $0 }
                ))
                LabeledContent("Versão instalada", value: updates.current.description)
                Button("Procurar agora") { Task { await updates.check(userInitiated: true) } }
                    .disabled(updates.checking)
            } header: {
                Text("Atualizações")
            } footer: {
                Text("O CodeLab olha as versões publicadas no GitHub ao abrir e a cada 6 horas, e só instala quando você clicar em Atualizar.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Editor", selection: $draft.editorBundleID) {
                    ForEach(editorChoices, id: \.bundleID) { Text($0.name).tag($0.bundleID) }
                }
            }

            Section {
                Picker("Claude Code e Codex", selection: Binding(
                    get: { draft.aiPermissionLevel },
                    set: { draft.aiPermission = $0 }
                )) {
                    ForEach(AIPermissionLevel.allCases) { Text($0.label).tag($0) }
                }
            } header: {
                Text("Assistentes de IA")
            } footer: {
                Text("\"Fazer tudo sem perguntar\" deixa o assistente rodar qualquer comando no Terminal e mexer em qualquer arquivo. Use em projetos com Git, para dar para desfazer.")
                    .foregroundStyle(.secondary)
            }

            NetworkShareSection()

            Section("Portas (só em 127.0.0.1)") {
                portField("HTTP", value: $draft.httpPort)
                portField("HTTPS", value: $draft.httpsPort)
                portField("MariaDB", value: $draft.dbPort)
                portField("DNS .lab", value: $draft.dnsPort)
                SecureField("Senha do root do MariaDB", text: $draft.dbRootPassword)
            }

            HStack {
                if saved {
                    Label("Salvo. Reinicie o ambiente para aplicar portas e pastas.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Salvar") {
                    model.saveSettings(draft)
                    saved = true
                }
                .buttonStyle(.glassProminent)
                .disabled(draft == model.settings)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .onAppear { draft = model.settings }
        .onChange(of: draft) { _, _ in saved = false }
    }

    private var editorChoices: [(bundleID: String, name: String)] {
        var choices = Editor.installed
        if !choices.contains(where: { $0.bundleID == draft.editorBundleID }) {
            choices.insert((draft.editorBundleID, Editor.name(for: draft.editorBundleID)), at: 0)
        }
        return choices
    }

    private func folderRow(_ title: String, path: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack {
                Text(path.wrappedValue).lineLimit(1).truncationMode(.middle)
                Button("Escolher…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    panel.directoryURL = URL(fileURLWithPath: path.wrappedValue)
                    if panel.runModal() == .OK, let url = panel.url { path.wrappedValue = url.path }
                }
            }
        }
    }

    private func portField(_ title: String, value: Binding<Int>) -> some View {
        TextField(title, value: value, format: .number.grouping(.never))
    }
}
