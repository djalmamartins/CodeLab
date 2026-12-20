import AppKit
import CodeLabCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateModel.self) private var updates

    var body: some View {
        @Bindable var model = model
        @Bindable var updates = updates

        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            Group {
                switch model.selection {
                case .project(let id):
                    if let project = model.project(id: id) {
                        ProjectDetailView(project: project)
                            .id(project.id)
                    } else {
                        EnvironmentView()
                    }
                case .environment, .none:
                    EnvironmentView()
                }
            }
            .safeAreaInset(edge: .bottom) { StatusBanner() }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.showingNewProject = true
                } label: {
                    Label("Novo projeto", systemImage: "plus")
                }
                .help("Criar um projeto novo")

                AppearanceMenu()

                Menu {
                    Button("Adotar pasta existente…", systemImage: "folder.badge.plus") { model.beginAdopt() }
                    Button("Preparar este Mac…", systemImage: "checklist") { model.showingPrepareMac = true }
                } label: {
                    Label("Mais", systemImage: "ellipsis")
                }
                .help("Outras ações")
            }
        }
        .sheet(isPresented: $model.showingNewProject) {
            NewProjectSheet()
        }
        .sheet(isPresented: $model.showingPrepareMac) {
            PrepareMacView()
        }
        .sheet(isPresented: $updates.showingSheet) {
            UpdateSheet()
        }
        .sheet(item: $model.adoptRequest) { request in
            AdoptProjectSheet(folder: request.folder)
        }
    }
}

struct FolderRequest: Identifiable {
    let folder: URL
    var id: String { folder.path }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        List(selection: $model.selection) {
            Section {
                Label {
                    Text("Ambiente")
                } icon: {
                    Image(systemName: "shippingbox.fill")
                        .foregroundStyle(model.isEnvironmentRunning ? Color.green : Color.secondary)
                }
                .tag(SidebarItem.environment)
            }

            Section("Projetos") {
                ForEach(model.projects) { project in
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(project.name)
                            Text(project.domain)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        ProjectIcon(project: project, size: 22)
                    }
                    .tag(SidebarItem.project(project.id))
                    .contextMenu { ProjectContextMenu(project: project) }
                }
                if model.projects.isEmpty {
                    Text("Nenhum projeto ainda")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        // Ícones dos sites: na abertura, quando muda a lista e a cada 10 minutos.
        .task(id: model.projects.map(\.id)) {
            while !Task.isCancelled {
                model.refreshFavicons()
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }
}

struct ProjectContextMenu: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        Button("Abrir no navegador", systemImage: "safari") { model.openInBrowser(project) }
        Button("Abrir no Finder", systemImage: "folder") { model.openInFinder(project.folderURL) }
        Button("Abrir no editor", systemImage: "chevron.left.forwardslash.chevron.right") { model.openInEditor(project.folderURL) }
        Button("Abrir no Terminal", systemImage: "terminal") { model.openInTerminal(project.folderURL) }
    }
}

/// Faixa de vidro no rodapé com o que está acontecendo, erros e avisos.
private struct StatusBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateModel.self) private var updates

    var body: some View {
        VStack(spacing: 8) {
            UpdateBanner()
            if model.environmentUpdatePending && model.isEnvironmentRunning && model.activity == nil {
                banner(tint: .blue) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.blue)
                    Text("O CodeLab foi atualizado e mudou a configuração do ambiente. Aplique quando puder; os sites ficam fora do ar por alguns segundos.")
                    Spacer(minLength: 0)
                    Button("Aplicar agora") { Task { await model.applyEnvironmentUpdate() } }
                    Button("Depois", systemImage: "xmark") { model.environmentUpdatePending = false }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            if let activity = model.activity {
                banner {
                    ProgressView().controlSize(.small)
                    Text(activity)
                }
            }
            if let error = model.errorMessage {
                MessageCard(message: error, kind: .error) { model.errorMessage = nil }
            }
            ForEach(model.warnings, id: \.self) { warning in
                MessageCard(message: warning, kind: .warning) { model.warnings.removeAll { $0 == warning } }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, hasContent ? 16 : 0)
        .animation(.smooth, value: model.activity)
        .animation(.smooth, value: model.errorMessage)
        .animation(.smooth, value: model.warnings)
        .animation(.smooth, value: updates.available?.tag)
    }

    private var hasContent: Bool {
        model.activity != nil || model.errorMessage != nil || !model.warnings.isEmpty
            || (updates.available != nil && !updates.showingSheet)
            || (model.environmentUpdatePending && model.isEnvironmentRunning)
    }

    private func banner<Content: View>(tint: Color? = nil, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) { content() }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 640, alignment: .leading)
            .glassEffect(tint.map { Glass.regular.tint($0.opacity(0.15)) } ?? .regular, in: .capsule)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Aviso de erro ou atenção: título curto em destaque, explicação em poucas linhas e,
/// quando vem saída técnica (Docker, Apache…), um "Detalhes" recolhido com botão de copiar.
struct MessageCard: View {
    enum Kind { case error, warning }

    let message: String
    let kind: Kind
    let close: () -> Void
    @State private var showingDetails = false

    private var parts: MessageParts { MessageParts(message) }
    private var tint: Color { kind == .error ? .red : .orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: kind == .error ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(tint)
                    .font(.body)
                VStack(alignment: .leading, spacing: 4) {
                    Text(parts.title).font(.callout.weight(.semibold))
                    if let summary = parts.summary {
                        Text(summary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Button("Fechar", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Fechar")
            }
            if let details = parts.details {
                HStack(spacing: 12) {
                    Button(showingDetails ? "Esconder detalhes" : "Detalhes", systemImage: showingDetails ? "chevron.up" : "chevron.down") {
                        withAnimation(.smooth) { showingDetails.toggle() }
                    }
                    Button("Copiar", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message, forType: .string)
                    }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .padding(.leading, 28)
                if showingDetails {
                    ScrollView {
                        Text(details)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                    .padding(8)
                    .background(.black.opacity(0.06), in: .rect(cornerRadius: 8))
                    .padding(.leading, 28)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(.regular.tint(tint.opacity(0.12)), in: .rect(cornerRadius: 16))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
