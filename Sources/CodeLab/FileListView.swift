import AppKit
import CodeLabCore
import SwiftUI

/// Navegador de arquivos do projeto: duplo clique entra na pasta ou abre o arquivo no editor.
struct FileListView: View {
    @Environment(AppModel.self) private var model
    let root: URL

    @State private var current: URL
    @State private var items: [FileItem] = []
    @State private var selection = Set<FileItem.ID>()
    @State private var showHidden = false
    @State private var loadError: String?

    init(root: URL) {
        self.root = root
        _current = State(initialValue: root)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Table(items, selection: $selection) {
                TableColumn("Nome") { item in
                    Label {
                        Text(item.name)
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                }
                TableColumn("Tamanho") { item in
                    Text(item.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—")
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90, max: 120)
                TableColumn("Modificado") { item in
                    Text(item.modified.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—")
                        .foregroundStyle(.secondary)
                }
                .width(min: 120, ideal: 160, max: 200)
            }
            .contextMenu(forSelectionType: FileItem.ID.self) { ids in
                if let url = ids.first {
                    Button("Abrir", systemImage: "arrow.up.forward.app") { open(url) }
                    Button("Abrir no editor", systemImage: "chevron.left.forwardslash.chevron.right") { model.openInEditor(url) }
                    Button("Mostrar no Finder", systemImage: "folder") { model.revealInFinder(url) }
                    Divider()
                    Button("Copiar caminho", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.path, forType: .string)
                    }
                }
            } primaryAction: { ids in
                if let url = ids.first { open(url) }
            }
            .overlay {
                if let loadError {
                    ContentUnavailableView("Não foi possível ler a pasta", systemImage: "folder.badge.questionmark", description: Text(loadError))
                } else if items.isEmpty {
                    ContentUnavailableView("Pasta vazia", systemImage: "folder")
                }
            }
        }
        .task(id: "\(current.path)|\(showHidden)") { reload() }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button("Voltar", systemImage: "chevron.left") { current = current.deletingLastPathComponent() }
                .labelStyle(.iconOnly)
                .disabled(current.standardizedFileURL.path == root.standardizedFileURL.path)
            breadcrumb
            Spacer()
            Toggle("Ocultos", isOn: $showHidden)
                .toggleStyle(.button)
            Button("Atualizar", systemImage: "arrow.clockwise") { reload() }
                .labelStyle(.iconOnly)
            Button("Abrir pasta no editor", systemImage: "chevron.left.forwardslash.chevron.right") { model.openInEditor(current) }
                .labelStyle(.iconOnly)
                .help("Abrir esta pasta no editor")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
    }

    private var breadcrumb: some View {
        let relative = current.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count)
        let parts = relative.split(separator: "/").map(String.init)
        return HStack(spacing: 4) {
            Button(root.lastPathComponent) { current = root }
            ForEach(parts.indices, id: \.self) { index in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                Button(parts[index]) {
                    current = parts[...index].reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
                }
            }
        }
        .font(.callout)
        .lineLimit(1)
    }

    private func open(_ url: URL) {
        if let item = items.first(where: { $0.url == url }), item.isDirectory {
            current = url
        } else {
            model.openInEditor(url)
        }
    }

    private func reload() {
        do {
            items = try FileBrowser.list(current, showHidden: showHidden)
            loadError = nil
        } catch {
            items = []
            loadError = error.localizedDescription
        }
        selection.removeAll()
    }
}
