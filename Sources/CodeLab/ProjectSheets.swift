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
                                    Text(RegisteredHosts.summary(item.sources))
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

/// Servidores de verdade do projeto (produção, homologação…), para abrir um terminal SSH neles.
/// Senhas vão para o Keychain do Mac; o projects.json guarda só endereço, usuário, porta e o caminho da chave.
struct ServersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project

    @State private var servers: [RemoteServer]
    /// Senhas digitadas agora. Em branco = manter a que já está no Keychain.
    @State private var passwords: [UUID: String] = [:]
    @State private var testing: UUID?
    @State private var results: [UUID: (ok: Bool, text: String)] = [:]

    init(project: Project) {
        self.project = project
        _servers = State(initialValue: project.servers ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if servers.isEmpty {
                    Section {
                        Text("Nenhum servidor. Cadastre o servidor onde \(project.name) roda de verdade para abrir um terminal nele com um clique.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach($servers) { $server in
                    Section {
                        TextField("Nome", text: $server.name, prompt: Text("Produção"))
                        HStack {
                            TextField("Endereço", text: $server.host, prompt: Text("meusite.com.br ou 203.0.113.10"))
                            TextField("Porta", value: $server.port, format: .number.grouping(.never))
                                .frame(width: 110)
                        }
                        TextField("Usuário", text: $server.user, prompt: Text("deploy"))
                        Picker("Entrar com", selection: $server.authentication) {
                            ForEach(RemoteServer.Authentication.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        switch server.authentication {
                        case .key:
                            HStack {
                                TextField("Chave", text: Binding(
                                    get: { server.keyPath ?? "" },
                                    set: { server.keyPath = $0 }
                                ), prompt: Text("Padrão do ~/.ssh e ssh-agent"))
                                Button("Escolher…") {
                                    if let path = chooseKey(current: server.keyPath) { server.keyPath = path }
                                }
                            }
                        case .password:
                            SecureField("Senha", text: Binding(
                                get: { passwords[server.id] ?? "" },
                                set: { passwords[server.id] = $0 }
                            ), prompt: Text(hasStoredPassword(server) ? "Guardada no Keychain (digite para trocar)" : "Senha do usuário no servidor"))
                        }
                        TextField("Pasta no servidor", text: Binding(
                            get: { server.remotePath ?? "" },
                            set: { server.remotePath = $0 }
                        ), prompt: Text("/var/www/\(project.name)"))
                        HStack(alignment: .firstTextBaseline) {
                            Button(testing == server.id ? "Testando…" : "Testar conexão", systemImage: "bolt.horizontal") {
                                Task { await test(server) }
                            }
                            .disabled(testing != nil)
                            if let result = results[server.id] {
                                Text(result.text)
                                    .font(.callout)
                                    .foregroundStyle(result.ok ? Color.green : Color.red)
                                    .lineLimit(4)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button("Remover", systemImage: "minus.circle.fill", role: .destructive) {
                                servers.removeAll { $0.id == server.id }
                                passwords[server.id] = nil
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(server.name.isEmpty ? "Servidor" : server.name)
                    }
                }
                Section {
                    Button("Adicionar servidor", systemImage: "plus") {
                        servers.append(RemoteServer(name: servers.isEmpty ? "Produção" : "", host: "", user: ""))
                    }
                    .buttonStyle(.borderless)
                } footer: {
                    Text("Na primeira conexão o CodeLab guarda a identidade do servidor em ~/.ssh/known_hosts; se ela mudar, o SSH recusa. Senhas ficam no Keychain do Mac; o macOS pode pedir para permitir o acesso na primeira vez (clique em Permitir Sempre).")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            SheetButtons(confirmTitle: "Salvar", canConfirm: model.activity == nil && testing == nil) {
                if model.setServers(servers, passwords: passwords, for: project) { dismiss() }
            }
        }
        .frame(width: 600, height: 600)
        .onDisappear(perform: forgetUnsavedPasswords)
    }

    private func hasStoredPassword(_ server: RemoteServer) -> Bool {
        (project.servers ?? []).contains { $0.id == server.id } && ServerKeychain.hasPassword(for: server)
    }

    /// O teste com senha precisa dela no Keychain (é de lá que o ssh lê).
    private func test(_ server: RemoteServer) async {
        testing = server.id
        results[server.id] = nil
        defer { testing = nil }
        do {
            try server.validate()
            if server.authentication == .password {
                if let password = passwords[server.id], !password.isEmpty {
                    try ServerKeychain.setPassword(password, for: server)
                } else if !ServerKeychain.hasPassword(for: server) {
                    throw CodeLabError.invalidProjectName("Digite a senha primeiro.")
                }
            }
            let folder = try await RemoteShell.test(server)
            results[server.id] = (true, "Conectou. Pasta: \(folder)")
        } catch {
            results[server.id] = (false, error.localizedDescription)
        }
    }

    /// Senhas guardadas só para testar um servidor que acabou não sendo salvo.
    private func forgetUnsavedPasswords() {
        let saved = Set((model.project(id: project.id)?.servers ?? []).map(\.id))
        for server in servers where server.authentication == .password && !saved.contains(server.id) {
            ServerKeychain.removePassword(for: server)
        }
    }

    private func chooseKey(current: String?) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        let home = NSHomeDirectory()
        panel.directoryURL = URL(fileURLWithPath: current.map { RemoteShell.expandedKeyPath($0) } ?? (home as NSString).appendingPathComponent(".ssh"))
        panel.prompt = "Escolher"
        panel.message = "Escolha a chave privada (o arquivo sem .pub), como id_ed25519."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let path = url.path
        return path.hasPrefix(home + "/") ? "~/" + path.dropFirst(home.count + 1) : path
    }
}

/// Logins de teste de cada ambiente do projeto. Aparecem no CodeLab Connect de quem abre o projeto pela rede.
struct TestLoginsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project

    @State private var logins: [TestLogin]

    init(project: Project) {
        self.project = project
        _logins = State(initialValue: project.testLogins ?? [])
    }

    /// Endereços para escolher: o principal, os subdomínios e os domínios extras.
    private var hosts: [String] {
        var list = [project.domain] + project.subdomainHosts + (project.extraDomains ?? [])
        for login in logins { if let host = login.host, !list.contains(host) { list.append(host) } }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if logins.isEmpty {
                    Section {
                        Text("Nenhum login. Cadastre os usuários de teste de \(project.name) (administrador, aluno, professor…) para quem testa pelo CodeLab Connect saber com qual entrar em cada ambiente.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach($logins) { $login in
                    Section {
                        TextField("Para quem", text: $login.label, prompt: Text("Administrador"))
                        HStack {
                            TextField("Ambiente", text: Binding(
                                get: { login.host ?? "" },
                                set: { login.host = $0.isEmpty ? nil : $0 }
                            ), prompt: Text(project.domain))
                            Menu {
                                ForEach(hosts, id: \.self) { host in
                                    Button(host) { login.host = host == project.domain ? nil : host }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .help("Escolher um endereço do projeto")
                        }
                        TextField("Usuário", text: $login.user, prompt: Text("admin@\(project.domain)"))
                        TextField("Senha", text: $login.password, prompt: Text("Senha de teste"))
                            .font(.body.monospaced())
                        HStack(alignment: .firstTextBaseline) {
                            TextField("Observação", text: Binding(
                                get: { login.note ?? "" },
                                set: { login.note = $0 }
                            ), prompt: Text("Opcional: ex. turma 5º A"))
                            Button("Remover", systemImage: "minus.circle.fill", role: .destructive) {
                                logins.removeAll { $0.id == login.id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(login.label.isEmpty ? "Login" : login.label)
                    }
                }
                Section {
                    Button("Adicionar login", systemImage: "plus") {
                        logins.append(TestLogin(label: logins.isEmpty ? "Administrador" : "", user: "", password: ""))
                    }
                    .buttonStyle(.borderless)
                } footer: {
                    Text("Use só usuários de teste: estes logins aparecem, com a senha, no CodeLab Connect dos computadores pareados quando o projeto está liberado na rede. Nunca coloque aqui senhas de produção.")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            SheetButtons(confirmTitle: "Salvar", canConfirm: model.activity == nil) {
                if model.setTestLogins(logins, for: project) { dismiss() }
            }
        }
        .frame(width: 560, height: 560)
    }
}
