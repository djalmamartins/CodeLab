import AppKit
import CodeLabCore
import SwiftUI

/// Criar projeto: você escolhe o nome e onde a pasta fica; o CodeLab monta pasta, domínio, HTTPS e banco.
struct NewProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var rawName = ""
    @State private var parentFolder: URL?
    @State private var layout: DocumentRootLayout = .publicFolder
    @State private var phpVersion: PHPVersion = .default
    @State private var createDatabase = true

    private var name: String { ProjectName.suggestion(from: rawName) }
    private var parent: URL { parentFolder ?? URL(fileURLWithPath: model.settings.effectiveParentFolder, isDirectory: true) }
    private var validationMessage: String? {
        guard !rawName.isEmpty else { return nil }
        do {
            try ProjectName.validate(name)
            if model.projects.contains(where: { $0.name == name }) { return "Já existe um projeto chamado \(name)." }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Nome", text: $rawName, prompt: Text("Loja da Ana"))
                    LabeledContent("Domínio") {
                        Text(name.isEmpty ? "—" : "https://\(name).lab")
                            .foregroundStyle(name.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                    }
                } footer: {
                    if let validationMessage {
                        Text(validationMessage).foregroundStyle(.red)
                    }
                }

                Section {
                    LabeledContent("Local") {
                        HStack {
                            Text(parent.path)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Escolher…") { chooseFolder() }
                        }
                    }
                    LabeledContent("Pasta do projeto") {
                        Text(name.isEmpty ? "—" : parent.appendingPathComponent(name).path)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Section {
                    Picker("Estrutura", selection: $layout) {
                        ForEach(DocumentRootLayout.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("PHP", selection: $phpVersion) {
                        ForEach(PHPVersion.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Criar banco \(name.isEmpty ? "" : ProjectName.databaseName(for: name))", isOn: $createDatabase)
                }
            }
            .formStyle(.grouped)

            SheetButtons(
                confirmTitle: "Criar projeto",
                canConfirm: !name.isEmpty && validationMessage == nil && model.activity == nil
            ) {
                let request = NewProjectRequest(name: name, parentFolder: parent, layout: layout, phpVersion: phpVersion, createDatabase: createDatabase)
                if await model.createProject(request) { dismiss() }
            }
        }
        .frame(width: 560)
        .navigationTitle("Novo projeto")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = parent
        panel.prompt = "Escolher"
        panel.message = "Onde a pasta do projeto vai ficar? Precisa estar dentro de \(model.settings.projectsRoot)."
        if panel.runModal() == .OK, let url = panel.url { parentFolder = url }
    }
}

/// Adotar uma pasta que já existe (por exemplo, um projeto antigo do htdocs do XAMPP).
struct AdoptProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let folder: URL

    @State private var rawName: String
    @State private var documentRoot: String
    @State private var phpVersion: PHPVersion = .default
    @State private var createDatabase = false

    init(folder: URL) {
        self.folder = folder
        _rawName = State(initialValue: ProjectName.suggestion(from: folder.lastPathComponent))
        _documentRoot = State(initialValue: FileBrowser.detectDocumentRoot(in: folder))
    }

    private var name: String { ProjectName.suggestion(from: rawName) }
    private var candidates: [String] {
        let subfolders = (try? FileBrowser.list(folder).filter(\.isDirectory).map(\.name)) ?? []
        return [""] + subfolders
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Pasta", value: folder.path)
                    TextField("Nome", text: $rawName)
                    LabeledContent("Domínio", value: name.isEmpty ? "—" : "https://\(name).lab")
                }
                Section {
                    Picker("Pasta pública", selection: $documentRoot) {
                        ForEach(candidates, id: \.self) { Text($0.isEmpty ? "Raiz do projeto" : "\($0)/").tag($0) }
                    }
                    Picker("PHP", selection: $phpVersion) {
                        ForEach(PHPVersion.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Criar banco \(name.isEmpty ? "" : ProjectName.databaseName(for: name))", isOn: $createDatabase)
                } footer: {
                    Text("Nenhum arquivo da pasta é alterado.").foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            SheetButtons(confirmTitle: "Adotar", canConfirm: !name.isEmpty && model.activity == nil) {
                if await model.adopt(folder: folder, name: name, phpVersion: phpVersion, documentRoot: documentRoot, createDatabase: createDatabase) {
                    dismiss()
                }
            }
        }
        .frame(width: 560)
    }
}

private struct SheetButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let confirmTitle: String
    let canConfirm: Bool
    let confirm: () async -> Void

    var body: some View {
        HStack {
            if let activity = model.activity {
                ProgressView().controlSize(.small)
                Text(activity).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            } else if let error = model.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red).lineLimit(3)
            }
            Spacer()
            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(confirmTitle) { Task { await confirm() } }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
                .disabled(!canConfirm)
        }
        .controlSize(.large)
        .padding(20)
    }
}
