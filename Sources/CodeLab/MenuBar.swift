import AppKit
import CodeLabCore
import SwiftUI

/// Ícone do CodeLab na barra de menus (canto superior direito), com status e atalhos.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateModel.self) private var updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.isEnvironmentRunning ? "CodeLab rodando" : (model.dockerRunning ? "CodeLab parado" : "Docker desligado"))

        Divider()

        if model.projects.isEmpty {
            Text("Nenhum projeto")
        } else {
            Menu("Abrir no navegador") {
                ForEach(model.projects) { project in
                    Button(project.domain) { model.openInBrowser(project) }
                }
            }
            Menu("Abrir no editor") {
                ForEach(model.projects) { project in
                    Button(project.name) { model.openInEditor(project.folderURL) }
                }
            }
            Menu("Abrir no Finder") {
                ForEach(model.projects) { project in
                    Button(project.name) { model.openInFinder(project.folderURL) }
                }
            }
        }

        Divider()

        Button("phpMyAdmin") { model.openURL(serviceURL("phpmyadmin.lab")) }
            .disabled(!model.isEnvironmentRunning)
        Button("E-mails (Mailpit)") { model.openURL(serviceURL("mail.lab")) }
            .disabled(!model.isEnvironmentRunning)

        Divider()

        if model.isEnvironmentRunning {
            Button("Parar ambiente") { Task { await model.stopEnvironment() } }
                .disabled(model.activity != nil)
        } else {
            Button("Iniciar ambiente") { Task { await model.startEnvironment() } }
                .disabled(model.activity != nil || !model.dockerRunning)
        }
        if let activity = model.activity {
            Text(activity)
        }

        Divider()

        if let release = updates.available {
            Button("Atualizar para \(release.version)…") {
                openWindow(id: "main")
                NSApp.activate()
                updates.showingSheet = true
            }
        } else {
            Button("Procurar atualizações…") {
                openWindow(id: "main")
                NSApp.activate()
                Task { await updates.check(userInitiated: true) }
            }
            .disabled(updates.checking)
        }
        Button("Abrir o CodeLab") {
            openWindow(id: "main")
            NSApp.activate()
        }
        .keyboardShortcut("o")
        Button("Sair do CodeLab") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func serviceURL(_ host: String) -> String {
        Project.address(host: host, secure: model.certificateAuthorityTrusted, httpPort: model.settings.httpPort, httpsPort: model.settings.httpsPort)
    }
}
