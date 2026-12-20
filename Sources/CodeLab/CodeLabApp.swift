import CodeLabCore
import SwiftUI

@main
struct CodeLabApp: App {
    @State private var model = AppModel()
    @State private var updates = UpdateModel()

    var body: some Scene {
        WindowGroup("CodeLab", id: "main") {
            RootView()
                .environment(model)
                .environment(updates)
                .frame(minWidth: 980, minHeight: 620)
                .task { await model.bootstrap() }
                .task { await updates.runPeriodicChecks() }
        }
        .windowToolbarStyle(.unified)
        .commands {
            // ⌘Q fecha mesmo com uma folha ou alerta aberto (o padrão do macOS às vezes não fecha).
            CommandGroup(replacing: .appTermination) {
                Button("Sair do CodeLab") { AppQuit.now() }
                    .keyboardShortcut("q", modifiers: [.command])
            }
            CommandGroup(after: .appInfo) {
                Button("Procurar atualizações…") { Task { await updates.check(userInitiated: true) } }
                    .disabled(updates.checking || updates.installing != nil)
            }
            CommandGroup(after: .newItem) {
                Button("Novo projeto…") { model.showingNewProject = true }
                    .keyboardShortcut("n", modifiers: [.command])
                Button("Adotar pasta existente…") { model.beginAdopt() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandMenu("Ambiente") {
                Button("Iniciar") { Task { await model.startEnvironment() } }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Parar") { Task { await model.stopEnvironment() } }
                Divider()
                Button("Atualizar status") { Task { await model.refresh() } }
                    .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(updates)
        }

        // Fica na barra de menus enquanto o app está aberto; o frasco cheio indica ambiente rodando.
        MenuBarExtra {
            MenuBarContent()
                .environment(model)
                .environment(updates)
        } label: {
            Image(systemName: model.isEnvironmentRunning ? "flask.fill" : "flask")
        }
        .menuBarExtraStyle(.menu)
    }
}
