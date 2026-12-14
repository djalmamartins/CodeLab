import CodeLabCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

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
                        Image(systemName: "globe")
                            .foregroundStyle(.tint)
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

    var body: some View {
        VStack(spacing: 8) {
            if let activity = model.activity {
                banner {
                    ProgressView().controlSize(.small)
                    Text(activity)
                }
            }
            if let error = model.errorMessage {
                banner(tint: .red) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(error).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("Fechar", systemImage: "xmark") { model.errorMessage = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            ForEach(model.warnings, id: \.self) { warning in
                banner(tint: .orange) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                    Text(warning).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("Fechar", systemImage: "xmark") { model.warnings.removeAll { $0 == warning } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, model.activity == nil && model.errorMessage == nil && model.warnings.isEmpty ? 0 : 16)
        .animation(.smooth, value: model.activity)
        .animation(.smooth, value: model.errorMessage)
        .animation(.smooth, value: model.warnings)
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
