import CodeLabCore
import SwiftUI

struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    let project: Project

    @State private var phpVersion: PHPVersion
    @State private var tab: Tab = .files
    @State private var confirmingRemoval = false
    @State private var editingDomains = false
    @State private var domainsDraft = ""
    @State private var editingSubdomains = false
    @State private var editingServers = false
    @State private var editingLogins = false
    @State private var found: [SubdomainDiscovery.Suggestion] = []

    private var taken: [SubdomainDiscovery.Taken] { SubdomainDiscovery.taken(for: project, in: model.projects) }
    private var registered: [SubdomainDiscovery.Registered] {
        SubdomainDiscovery.registered(for: project, in: model.projects, hosts: model.registeredHosts)
    }
    @State private var git: GitInfo?

    enum Tab: String, CaseIterable, Identifiable {
        case files = "Arquivos"
        case logs = "Logs"
        var id: String { rawValue }
    }

    init(project: Project) {
        self.project = project
        _phpVersion = State(initialValue: project.phpVersion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions
                details
            }
            .padding([.horizontal, .top], 28)
            .padding(.bottom, 16)

            Picker("Mostrar", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 240)
            .padding(.horizontal, 28)
            .padding(.bottom, 12)

            switch tab {
            case .files:
                FileListView(root: project.folderURL)
            case .logs:
                LogView(file: model.service.paths.logsDirectory.appendingPathComponent("\(project.name)-error.log"))
            }
        }
        .task(id: project.path) { git = await GitInfo.read(folder: project.folderURL) }
        .task(id: project) { found = SubdomainDiscovery.suggestions(for: project, in: model.projects) }
        .navigationTitle(project.name)
        .navigationSubtitle(project.domain)
        .onChange(of: phpVersion) { _, newValue in
            guard newValue != project.phpVersion else { return }
            var updated = project
            updated.phpVersion = newValue
            Task { await model.update(updated) }
        }
        .sheet(isPresented: $editingSubdomains) { SubdomainsSheet(project: project) }
        .sheet(isPresented: $editingServers) { ServersSheet(project: project) }
        .sheet(isPresented: $editingLogins) { TestLoginsSheet(project: project) }
        .confirmationDialog("Remover \(project.name) do CodeLab?", isPresented: $confirmingRemoval) {
            Button("Remover", role: .destructive) { Task { await model.remove(project) } }
        } message: {
            Text("O domínio \(project.domain) para de funcionar. A pasta, os arquivos e o banco de dados continuam intactos.")
        }
    }

    private var domainsEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Domínios extras").font(.headline)
            Text("Além de \(project.domain), www e *.\(project.domain). Separe por vírgula. Exemplo: talk.connect.lab")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("talk.connect.lab", text: $domainsDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveDomains)
            HStack {
                Spacer()
                Button("Cancelar") { editingDomains = false }
                    .keyboardShortcut(.cancelAction)
                Button("Salvar", action: saveDomains)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func saveDomains() {
        let domains = domainsDraft.split(separator: ",").map { String($0) }
        editingDomains = false
        Task { await model.setExtraDomains(domains, for: project) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(.largeTitle.weight(.semibold))
                Link(model.url(for: project).absoluteString, destination: model.url(for: project))
                    .font(.title3)
            }
            Spacer()
            let container = model.container(for: project)
            if !project.isDockerApp {
            Label(container?.isRunning == true ? "Container \(project.name)" : "Container parado",
                  systemImage: container?.isRunning == true ? "shippingbox.fill" : "shippingbox")
                .font(.callout.weight(.medium))
                .foregroundStyle(container?.isRunning == true ? Color.primary : Color.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .capsule)
            }
            Label(model.hasCertificate(project) ? "HTTPS" : "Só HTTP", systemImage: model.hasCertificate(project) ? "lock.fill" : "lock.open")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .capsule)
        }
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button("Abrir no navegador", systemImage: "safari") { model.openInBrowser(project) }
                    .buttonStyle(.glassProminent)
                Button("Finder", systemImage: "folder") { model.openInFinder(project.folderURL) }
                Button("Editor", systemImage: "chevron.left.forwardslash.chevron.right") { model.openInEditor(project.folderURL) }
                if !project.isDockerApp {
                    Button("Terminal do projeto", systemImage: "terminal") { model.openProjectShell(project) }
                        .help("Abre um shell dentro do container \(project.name), com PHP \(project.phpVersion.rawValue), composer e git")
                }
                Menu {
                    ForEach(AIAssistant.allCases) { assistant in
                        Button(assistant.installedPath == nil ? "Instalar \(assistant.title)…" : assistant.title) {
                            model.openAssistant(assistant, for: project)
                        }
                    }
                } label: {
                    Label("IA", systemImage: "sparkles")
                }
                .menuStyle(.button)
                .fixedSize()
                .help("Abre o Claude Code ou o Codex na pasta do projeto (permissões em Ajustes)")
                Spacer()
                Menu {
                    if project.database == nil {
                        Button("Criar banco \(ProjectName.databaseName(for: project.name))", systemImage: "cylinder") {
                            Task { await model.createDatabase(for: project) }
                        }
                    }
                    Toggle("Abrir \(project.domain) no www", isOn: Binding(
                        get: { project.preferWWW == true },
                        set: { newValue in
                            var updated = project
                            updated.preferWWW = newValue ? true : nil
                            Task { await model.update(updated) }
                        }
                    ))
                    Button("Terminal do Mac nesta pasta", systemImage: "apple.terminal") { model.openInTerminal(project.folderURL) }
                    Button("Gerar configuração de novo", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await model.update(project) }
                    }
                    Divider()
                    Button("Remover do CodeLab…", systemImage: "trash", role: .destructive) { confirmingRemoval = true }
                } label: {
                    Label("Mais", systemImage: "ellipsis")
                }
                .menuStyle(.button)
                .fixedSize()
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .disabled(model.activity != nil)
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Text("Pasta").foregroundStyle(.secondary)
                Text(project.path).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
            }
            if let upstream = project.upstream {
                GridRow {
                    Text("Ambiente").foregroundStyle(.secondary)
                    Text("Docker próprio · \(upstream) · rede \(project.dockerNetwork ?? "—")\(project.websocket == true ? " · WebSocket" : "")")
                        .textSelection(.enabled)
                }
            } else {
            GridRow {
                Text("Pasta pública").foregroundStyle(.secondary)
                Text(project.documentRoot.isEmpty ? "Raiz do projeto" : "\(project.documentRoot)/")
            }
            GridRow {
                Text("PHP").foregroundStyle(.secondary)
                Picker("PHP", selection: $phpVersion) {
                    ForEach(PHPVersion.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(model.activity != nil)
            }
            }
            GridRow {
                Text("Git").foregroundStyle(.secondary)
                if let git {
                    HStack(spacing: 8) {
                        if let url = git.webURL, let name = git.shortName {
                            Link(name, destination: url)
                        } else {
                            Text(git.remote == nil ? "Sem repositório remoto" : (git.remote ?? ""))
                        }
                        if let branch = git.branch {
                            Label(branch, systemImage: "arrow.triangle.branch").foregroundStyle(.secondary)
                        }
                        Text(git.changedFiles == 0 ? "sem alterações" : "\(git.changedFiles) \(git.changedFiles == 1 ? "alteração" : "alterações") não salvas no Git")
                            .foregroundStyle(git.changedFiles == 0 ? Color.secondary : Color.orange)
                    }
                    .textSelection(.enabled)
                } else {
                    Text("A pasta não é um repositório Git").foregroundStyle(.secondary)
                }
            }
            GridRow {
                Text("Rede local").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Toggle("Liberar na rede", isOn: Binding(
                        get: { project.isSharedOnLAN },
                        set: { newValue in Task { await model.setShared(newValue, for: project) } }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(model.activity != nil)
                    if project.isSharedOnLAN && !model.settings.isLANSharingEnabled {
                        Text("Ligue \"Compartilhar projetos na rede\" nos Ajustes para valer.")
                            .foregroundStyle(.orange)
                    } else if project.isSharedOnLAN {
                        Text("Outros computadores pareados abrem \(project.domain)").foregroundStyle(.secondary)
                    } else {
                        Text("Só neste Mac").foregroundStyle(.secondary)
                    }
                }
            }
            GridRow {
                Text("Logins de teste").foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let logins = project.testLogins, !logins.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(logins) { login in
                                Text("\(login.label.isEmpty ? "Login" : login.label): \(login.user)  ·  \(login.host ?? project.domain)")
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                            }
                        }
                    } else {
                        Text("Nenhum")
                    }
                    Button("Editar…") { editingLogins = true }
                        .controlSize(.small)
                }
            }
            GridRow {
                Text("Subdomínios").foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let subdomains = project.subdomains, !subdomains.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(subdomains) { subdomain in
                                HStack(spacing: 6) {
                                    let address = Project.address(host: project.host(for: subdomain), secure: model.hasCertificate(project),
                                                                  httpPort: model.settings.httpPort, httpsPort: model.settings.httpsPort)
                                    if let url = URL(string: address) {
                                        Link(project.host(for: subdomain), destination: url)
                                    }
                                    Text("→ \(subdomain.kind.label.lowercased()) \(subdomain.target)")
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    } else if taken.isEmpty && registered.isEmpty {
                        Text("Nenhum")
                    }
                    if !registered.isEmpty {
                        Text("Pelo curinga: \(registered.map(\.name).joined(separator: ", "))")
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .help(registered.map { "\($0.host): \($0.sources.joined(separator: ", "))" }.joined(separator: "\n"))
                    }
                    if !taken.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(taken) { item in
                                Text("\(item.host) → projeto \(item.owner)").foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                    }
                    if !found.isEmpty {
                        Text("\(found.count) \(found.count == 1 ? "pasta encontrada" : "pastas encontradas"): \(found.map(\.name).joined(separator: ", "))")
                            .foregroundStyle(.orange)
                            .help("Clique em Editar… para transformar em subdomínio")
                    }
                    Button("Editar…") { editingSubdomains = true }
                        .controlSize(.small)
                        .disabled(model.activity != nil)
                }
            }
            GridRow {
                Text("Outros domínios").foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text((project.extraDomains ?? []).isEmpty ? "Nenhum" : (project.extraDomains ?? []).joined(separator: ", "))
                        .textSelection(.enabled)
                    Button("Editar…") {
                        domainsDraft = (project.extraDomains ?? []).joined(separator: ", ")
                        editingDomains = true
                    }
                    .controlSize(.small)
                    .disabled(model.activity != nil)
                    .popover(isPresented: $editingDomains, arrowEdge: .bottom) { domainsEditor }
                }
            }
            GridRow {
                Text("Servidores").foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let servers = project.servers, !servers.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(servers) { server in
                                HStack(spacing: 8) {
                                    Button("\(server.name)", systemImage: "terminal") { model.openServerShell(server, for: project) }
                                        .controlSize(.small)
                                        .help("Abre o Terminal já conectado por SSH em \(server.summary)\(server.remotePath.map { ", na pasta \($0)" } ?? "")")
                                    Text("\(server.summary)\(server.remotePath.map { "  ·  \($0)" } ?? "")")
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    } else {
                        Text("Nenhum")
                    }
                    Button("Editar…") { editingServers = true }
                        .controlSize(.small)
                }
            }
            GridRow {
                Text("Banco").foregroundStyle(.secondary)
                Text(project.database.map { "\($0)  ·  host db, usuário root" } ?? "Nenhum")
                    .textSelection(.enabled)
            }
        }
        .font(.callout)
    }
}

/// Últimas linhas do log de erros do Apache para o projeto.
private struct LogView: View {
    let file: URL
    @State private var text = ""

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Sem erros registrados." : text)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
        }
        .task(id: file) {
            while !Task.isCancelled {
                if let data = try? Data(contentsOf: file) {
                    text = String(decoding: data.suffix(60_000), as: UTF8.self)
                } else {
                    text = ""
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
