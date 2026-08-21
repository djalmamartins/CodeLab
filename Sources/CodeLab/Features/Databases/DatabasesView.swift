import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers
#endif

struct DatabasesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newDatabase = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Databases")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Manage MariaDB databases from XAMPP.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { openPHPMyAdmin() } label: {
                        Label("phpMyAdmin", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                    Button { Task { await appState.refreshDatabases() } } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 10) {
                    TextField("new_project_db", text: $newDatabase)
                        .textFieldStyle(.plain)
                        .padding(11)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                    Button {
                        Task {
                            if await appState.createDatabase(named: newDatabase) {
                                newDatabase = ""
                            }
                        }
                    } label: {
                        Label("Create Database", systemImage: "plus")
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                    .disabled(newDatabase.isEmpty)
                }
                .padding(16)
                .codeLabCard()

                VStack(spacing: 0) {
                    HStack {
                        Text("MariaDB").font(.headline)
                        Spacer()
                        Text("\(appState.databases.count) databases")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(16)
                    Divider().overlay(Color.white.opacity(0.06))

                    ForEach(appState.databases) { db in
                        HStack(spacing: 12) {
                            Image(systemName: db.isSystem ? "lock.shield.fill" : "cylinder.fill")
                                .foregroundStyle(db.isSystem ? Color.secondary : Color.codeLabGreen)
                            Text(db.name).fontWeight(.semibold)
                            Spacer()
                            if db.name.hasSuffix("_db") {
                                Text("CodeLab convention")
                                    .font(.caption2).foregroundStyle(Color.codeLabPurple)
                            }
                            if !db.isSystem {
                                Button {
                                    exportDatabase(db.name)
                                } label: {
                                    Label("Export", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.bordered)

                                Button {
                                    importDatabase(db.name)
                                } label: {
                                    Label("Import", systemImage: "square.and.arrow.down")
                                }
                                .buttonStyle(.bordered)

                                Button(role: .destructive) {
                                    Task { await appState.deleteDatabase(named: db.name) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Text("System").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        Divider().overlay(Color.white.opacity(0.05))
                    }
                }
                .codeLabCard()

                if let message = appState.databaseMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .task { await appState.refreshDatabases() }
    }


    private func exportDatabase(_ name: String) {
        #if canImport(AppKit)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(name).sql"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            Task { await appState.exportDatabase(named: name, to: url.path) }
        }
        #endif
    }

    private func importDatabase(_ name: String) {
        #if canImport(AppKit)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            Task { await appState.importDatabase(named: name, from: url.path) }
        }
        #endif
    }

    private func openPHPMyAdmin() {
        #if canImport(AppKit)
        if let url = URL(string: "http://localhost/phpmyadmin/") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}
