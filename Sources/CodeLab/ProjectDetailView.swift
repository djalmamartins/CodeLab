import CodeLabCore
import SwiftUI

struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    let project: Project

    @State private var phpVersion: PHPVersion
    @State private var tab: Tab = .overview
    @State private var loginDraft: TestLogin?
    @State private var revealed: Set<UUID> = []
    @State private var copied: String?
    @State private var confirmingRemoval = false
    @State private var editingDomains = false
    @State private var domainsDraft = ""
    @State private var editingSubdomains = false
    @State private var editingServers = false
    @State private var found: [SubdomainDiscovery.Suggestion] = []

    private var taken: [SubdomainDiscovery.Taken] { SubdomainDiscovery.taken(for: project, in: model.projects) }
    private var registered: [SubdomainDiscovery.Registered] {
        SubdomainDiscovery.registered(for: project, in: model.projects, hosts: model.registeredHosts)
    }
    @State private var git: GitInfo?

    enum Tab: String, CaseIterable, Identifiable {
        case overview = "Visão geral"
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
            }
            .padding([.horizontal, .top], 28)
            .padding(.bottom, 16)

            Picker("Mostrar", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 340)
            .padding(.horizontal, 28)
            .padding(.bottom, 12)

            switch tab {
            case .overview:
                overview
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
        .sheet(item: $loginDraft) { login in LoginEditorSheet(project: project, login: login) }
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
        HStack(alignment: .center, spacing: 14) {
            ProjectIcon(project: project, size: 56)
                .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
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

    // MARK: - Visão geral

    private var overview: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 16) {
                environmentsCard
                    .frame(minWidth: 380, maxWidth: .infinity)
                VStack(spacing: 16) {
                    networkCard
                    projectCard
                    serversCard
                }
                .frame(minWidth: 280, idealWidth: 340, maxWidth: 380)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
    }

    /// Um endereço do projeto e de onde ele vem.
    private struct Address: Identifiable {
        let host: String
        let detail: String
        var id: String { host }
    }

    private var environments: [Address] {
        var list = [Address(host: project.domain, detail: "site principal")]
        func add(_ host: String, _ detail: String) {
            if !list.contains(where: { $0.host == host }) { list.append(Address(host: host, detail: detail)) }
        }
        for subdomain in project.subdomains ?? [] {
            add(project.host(for: subdomain), "\(subdomain.kind.label.lowercased()) \(subdomain.target)")
        }
        for domain in project.extraDomains ?? [] { add(domain, "domínio extra") }
        for item in registered { add(item.host, "pelo curinga") }
        for login in project.testLogins ?? [] { if let host = login.host { add(host, "pelo curinga") } }
        return list
    }

    private func logins(for host: String) -> [TestLogin] {
        (project.testLogins ?? []).filter { ($0.host ?? project.domain) == host }
    }

    private func address(_ host: String) -> String {
        Project.address(host: host, secure: model.hasCertificate(project),
                        httpPort: model.settings.httpPort, httpsPort: model.settings.httpsPort)
    }

    private var environmentsCard: some View {
        let all = environments
        let loginCount = project.testLogins?.count ?? 0
        return Card {
            HStack(spacing: 10) {
                Text("Ambientes e logins de teste").font(.headline)
                Spacer()
                Text("\(all.count) \(all.count == 1 ? "endereço" : "endereços")\(loginCount > 0 ? " · \(loginCount) \(loginCount == 1 ? "login" : "logins")" : "")")
                    .foregroundStyle(.secondary)
                Button("Subdomínio", systemImage: "plus") { editingSubdomains = true }
                    .controlSize(.small)
                    .disabled(model.activity != nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            ForEach(all) { environment in
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Text(environment.host).fontWeight(.medium)
                            Text("· \(environment.detail)").foregroundStyle(.secondary).font(.callout)
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button("Login", systemImage: "plus") {
                            loginDraft = TestLogin(label: "", host: environment.host == project.domain ? nil : environment.host, user: "", password: "")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.tint)
                        .help("Cadastrar um login de teste para \(environment.host)")
                        Button("Abrir", systemImage: "arrow.up.right") { model.openURL(address(environment.host)) }
                            .controlSize(.small)
                    }
                    let mine = logins(for: environment.host)
                    if !mine.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(mine) { login in loginCard(login) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            if !taken.isEmpty || !found.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(taken) { item in
                        Text("\(item.host) → projeto \(item.owner)").foregroundStyle(.secondary)
                    }
                    if !found.isEmpty {
                        Text("\(found.count) \(found.count == 1 ? "pasta encontrada" : "pastas encontradas") que podem virar subdomínio: \(found.map(\.name).joined(separator: ", "))")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func loginCard(_ login: TestLogin) -> some View {
        let shown = revealed.contains(login.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill").foregroundStyle(.yellow)
                Text(login.label.isEmpty ? "Login" : login.label).fontWeight(.semibold)
                Spacer()
                if let note = login.note {
                    Text(note).foregroundStyle(.secondary).lineLimit(1).font(.caption)
                }
                Button("Editar", systemImage: "pencil") { loginDraft = login }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                if !login.user.isEmpty {
                    GridRow {
                        Text("Usuário").foregroundStyle(.secondary)
                        Text(login.user).font(.callout.monospaced()).lineLimit(1).textSelection(.enabled)
                        HStack(spacing: 2) {
                            Spacer()
                            copyButton(login.user)
                        }
                    }
                }
                if !login.password.isEmpty {
                    GridRow {
                        Text("Senha").foregroundStyle(.secondary)
                        Text(shown ? login.password : String(repeating: "•", count: min(max(login.password.count, 6), 12)))
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .textSelection(.enabled)
                        HStack(spacing: 2) {
                            Spacer()
                            Button(shown ? "Ocultar" : "Mostrar", systemImage: shown ? "eye.slash" : "eye") {
                                if shown { revealed.remove(login.id) } else { revealed.insert(login.id) }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            copyButton(login.password)
                        }
                    }
                }
            }
            .font(.callout)
        }
        .padding(10)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.separator))
    }

    private func copyButton(_ text: String) -> some View {
        Button("Copiar", systemImage: copied == text ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = text
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if copied == text { copied = nil }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(copied == text ? Color.green : Color.secondary)
        .help("Copiar")
    }

    private var networkCard: some View {
        Card {
            CardTitle("Rede local")
            Divider()
            CardRow("Liberar na rede") {
                Toggle("Liberar na rede", isOn: Binding(
                    get: { project.isSharedOnLAN },
                    set: { newValue in Task { await model.setShared(newValue, for: project) } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(model.activity != nil)
            }
            Divider()
            Group {
                if project.isSharedOnLAN && !model.settings.isLANSharingEnabled {
                    Text("Ligue \"Compartilhar projetos na rede\" nos Ajustes para valer.").foregroundStyle(.orange)
                } else if project.isSharedOnLAN {
                    Text("Os computadores pareados abrem \(project.domain) e veem os logins de teste. Use só usuários de teste.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Só neste Mac.").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var projectCard: some View {
        Card {
            CardTitle("Projeto")
            Divider()
            CardRow("Pasta") {
                Text(project.path).lineLimit(1).truncationMode(.head).textSelection(.enabled).help(project.path)
            }
            if let upstream = project.upstream {
                Divider()
                CardRow("Docker") {
                    Text("\(upstream)\(project.websocket == true ? " · WebSocket" : "")")
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            } else {
                Divider()
                CardRow("Pasta pública") {
                    Text(project.documentRoot.isEmpty ? "Raiz do projeto" : "\(project.documentRoot)/")
                }
                Divider()
                CardRow("PHP") {
                    Picker("PHP", selection: $phpVersion) {
                        ForEach(PHPVersion.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(model.activity != nil)
                }
            }
            Divider()
            CardRow("Git") {
                if let git {
                    HStack(spacing: 6) {
                        if let url = git.webURL, let name = git.shortName {
                            Link(name, destination: url).lineLimit(1)
                        } else {
                            Text(git.remote == nil ? "Sem remoto" : (git.remote ?? "")).lineLimit(1).truncationMode(.middle)
                        }
                        Text(git.changedFiles == 0 ? "sem alterações" : "\(git.changedFiles) \(git.changedFiles == 1 ? "alteração" : "alterações")")
                            .foregroundStyle(git.changedFiles == 0 ? Color.green : Color.orange)
                    }
                    .help(git.branch.map { "Branch \($0)" } ?? "")
                } else {
                    Text("Não é um repositório Git").foregroundStyle(.secondary)
                }
            }
            Divider()
            CardRow("Banco") {
                Text(project.database ?? "Nenhum").textSelection(.enabled)
                    .help(project.database.map { "\($0) · host db, usuário root" } ?? "")
            }
            Divider()
            CardRow("Outros domínios") {
                HStack(spacing: 6) {
                    Text((project.extraDomains ?? []).isEmpty ? "Nenhum" : (project.extraDomains ?? []).joined(separator: ", "))
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Button("Editar…") {
                        domainsDraft = (project.extraDomains ?? []).joined(separator: ", ")
                        editingDomains = true
                    }
                    .controlSize(.small)
                    .disabled(model.activity != nil)
                    .popover(isPresented: $editingDomains, arrowEdge: .bottom) { domainsEditor }
                }
            }
        }
    }

    private var serversCard: some View {
        Card {
            HStack {
                Text("Servidores").font(.headline)
                Spacer()
                Button("Editar…") { editingServers = true }.controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            if let servers = project.servers, !servers.isEmpty {
                ForEach(servers) { server in
                    Divider()
                    HStack(spacing: 8) {
                        Button(server.name, systemImage: "terminal") { model.openServerShell(server, for: project) }
                            .controlSize(.small)
                            .help("Abre o Terminal já conectado por SSH em \(server.summary)\(server.remotePath.map { ", na pasta \($0)" } ?? "")")
                        Spacer()
                        Text(server.summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            } else {
                Divider()
                Text("Nenhum. Cadastre o servidor de produção para abrir um terminal nele.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
    }
}

// MARK: - Cartões

/// Cartão da visão geral: fundo claro, cantos arredondados e borda fina, como no CodeLab Connect.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator.opacity(0.6)))
    }
}

struct CardTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.headline)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
    }
}

struct CardRow<Value: View>: View {
    let label: String
    let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// Ícone do site do projeto (favicon). Sem ícone, a inicial num quadrado colorido.
struct ProjectIcon: View {
    @Environment(AppModel.self) private var model
    let project: Project
    var size: CGFloat = 22

    var body: some View {
        let radius = size * 0.26
        Group {
            if let image = model.favicons[project.id] {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.12)
                    .frame(width: size, height: size)
                    .background(.white, in: RoundedRectangle(cornerRadius: radius))
                    .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.black.opacity(0.08)))
            } else {
                Text(project.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Self.gradient(for: project.name), in: RoundedRectangle(cornerRadius: radius))
            }
        }
    }

    /// Cor fixa por nome, para cada projeto ter sempre a mesma.
    static func gradient(for name: String) -> LinearGradient {
        let palettes: [(Color, Color)] = [
            (.blue, .purple), (.orange, .red), (.teal, .blue), (.pink, .purple),
            (.green, .teal), (.indigo, .blue), (.mint, .green), (.purple, .pink),
        ]
        let index = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % palettes.count
        return LinearGradient(colors: [palettes[index].0, palettes[index].1], startPoint: .topLeading, endPoint: .bottomTrailing)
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
