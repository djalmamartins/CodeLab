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

/// Subdomínios do projeto: cada um serve uma pasta, redireciona para um endereço ou encaminha para um container.
struct SubdomainsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project

    private struct Row: Identifiable {
        let id = UUID()
        var name: String
        var kind: Subdomain.Kind
        var target: String
    }

    @State private var rows: [Row]
    @State private var suggestions: [SubdomainDiscovery.Suggestion] = []
    @State private var taken: [SubdomainDiscovery.Taken] = []
    @State private var registered: [SubdomainDiscovery.Registered] = []

    private var pendingRegistered: [SubdomainDiscovery.Registered] {
        registered.filter { item in !rows.contains { $0.name == item.name } }
    }

    /// Sugestões que ainda não estão na lista sendo editada.
    private var pendingSuggestions: [SubdomainDiscovery.Suggestion] {
        suggestions.filter { suggestion in !rows.contains { $0.name == suggestion.name || $0.target == suggestion.folder } }
    }

    init(project: Project) {
        self.project = project
        let prefix = project.path.hasSuffix("/") ? project.path : project.path + "/"
        _rows = State(initialValue: (project.subdomains ?? []).map { subdomain in
            // Pastas dentro do projeto aparecem relativas (api/public), que é como a gente pensa nelas.
            let target = subdomain.kind == .folder && subdomain.target.hasPrefix(prefix)
                ? String(subdomain.target.dropFirst(prefix.count)) : subdomain.target
            return Row(name: subdomain.name, kind: subdomain.kind, target: target)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if rows.isEmpty {
                        Text("Nenhum subdomínio. Todos os endereços *.\(project.domain) abrem o site principal.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach($rows) { $row in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                TextField("Subdomínio", text: $row.name, prompt: Text("api"))
                                    .labelsHidden()
                                    .frame(width: 120)
                                Text(".\(project.domain)").foregroundStyle(.secondary)
                                Spacer()
                                Picker("Destino", selection: $row.kind) {
                                    ForEach(Subdomain.Kind.allCases) { kind in
                                        Text(kind.label).tag(kind).disabled(kind == .folder && project.isDockerApp)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                                Button("Remover", systemImage: "minus.circle.fill") {
                                    rows.removeAll { $0.id == row.id }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                TextField(row.kind.label, text: $row.target, prompt: Text(row.kind.placeholder))
                                    .labelsHidden()
                                if row.kind == .folder {
                                    Button("Escolher…") {
                                        if let path = chooseFolder(current: row.target) { row.target = path }
                                    }
                                }
                            }
                            Text(hint(for: row.kind))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Subdomínios de \(project.domain)")
                } footer: {
                    Button("Adicionar subdomínio", systemImage: "plus") {
                        rows.append(Row(name: "", kind: project.isDockerApp ? .proxy : .folder, target: ""))
                    }
                    .buttonStyle(.borderless)
                }

                if !pendingSuggestions.isEmpty {
                    Section {
                        ForEach(pendingSuggestions) { suggestion in
                            HStack {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(suggestion.name).\(project.domain)")
                                        Text("\(suggestion.folder)  ·  \(suggestion.reason)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: suggestion.isGitRepository ? "arrow.triangle.branch" : "folder")
                                }
                                Spacer()
                                Button("Adicionar") { add(suggestion) }
                            }
                        }
                    } header: {
                        Text("Encontrados na pasta do projeto")
                    } footer: {
                        HStack {
                            Text("Adicione e clique em Salvar para ativar.").foregroundStyle(.secondary)
                            Spacer()
                            Button("Adicionar todos") { for suggestion in pendingSuggestions { add(suggestion) } }
                                .buttonStyle(.borderless)
                        }
                    }
                }

                if !pendingRegistered.isEmpty {
                    Section {
                        ForEach(pendingRegistered) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.host)
                                    Text(item.sources.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                if (try? Subdomain.validate(name: item.name)) != nil {
                                    Button("Adicionar") { add(item) }
                                }
                            }
                        }
                    } header: {
                        Text("Já registrados no Mac")
                    } footer: {
                        Text(project.isDockerApp
                             ? "Hoje eles respondem pelo curinga *.\(project.domain), e o app do container escolhe a área pelo endereço. Adicionar fixa o subdomínio, encaminhando para \(project.upstream ?? "o container")."
                             : "Hoje eles abrem o site principal pelo curinga *.\(project.domain). Adicione para escolher outra pasta ou destino.")
                            .foregroundStyle(.secondary)
                    }
                }

                if !taken.isEmpty {
                    Section("Atendidos por outros projetos") {
                        ForEach(taken) { item in
                            LabeledContent(item.host) {
                                Text("projeto \(item.owner)").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .task(id: project) {
                suggestions = SubdomainDiscovery.suggestions(for: project, in: model.projects)
                taken = SubdomainDiscovery.taken(for: project, in: model.projects)
                registered = SubdomainDiscovery.registered(for: project, in: model.projects, hosts: model.registeredHosts)
            }

            SheetButtons(confirmTitle: "Salvar", canConfirm: model.activity == nil) {
                let subdomains = rows.map { Subdomain(name: $0.name, kind: $0.kind, target: $0.target) }
                if await model.setSubdomains(subdomains, for: project) { dismiss() }
            }
        }
        .frame(width: 600, height: 540)
    }

    private func add(_ item: SubdomainDiscovery.Registered) {
        if let upstream = project.upstream {
            rows.append(Row(name: item.name, kind: .proxy, target: upstream))
        } else {
            let folder = FileManager.default.fileExists(atPath: project.resolveFolder(item.name)) ? item.name : project.documentRoot
            rows.append(Row(name: item.name, kind: .folder, target: folder))
        }
    }

    private func add(_ suggestion: SubdomainDiscovery.Suggestion) {
        rows.append(Row(name: suggestion.name, kind: .folder, target: suggestion.folder))
    }

    private func hint(for kind: Subdomain.Kind) -> String {
        switch kind {
        case .folder:
            return "Caminho relativo à pasta do projeto ou absoluto, dentro de \(model.settings.projectsRoot). Usa o PHP \(project.phpVersion.rawValue) do projeto. Se a pasta não existir, o CodeLab cria."
        case .redirect:
            return "O navegador vai para esse endereço, mantendo o caminho: /contato vira …/contato."
        case .proxy:
            return "O Apache busca a resposta nesse endereço e devolve com o domínio .lab, inclusive WebSocket. Para algo rodando no Mac use host.docker.internal; para um container, o nome dele."
        }
    }

    private func chooseFolder(current: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: current.isEmpty ? project.path : project.resolveFolder(current), isDirectory: true)
        panel.prompt = "Escolher"
        panel.message = "Pasta que o subdomínio vai servir. Precisa estar dentro de \(model.settings.projectsRoot)."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let prefix = project.path.hasSuffix("/") ? project.path : project.path + "/"
        return url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.path
    }
}
