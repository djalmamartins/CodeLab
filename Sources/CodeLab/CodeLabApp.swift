import CodeLabCore
import SwiftUI

@main
struct CodeLabApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("CodeLab", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 620)
                .task { await model.bootstrap() }
        }
        .windowToolbarStyle(.unified)
        .commands {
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
        }

        // Fica na barra de menus enquanto o app está aberto; o frasco cheio indica ambiente rodando.
        MenuBarExtra {
            MenuBarContent()
                .environment(model)
        } label: {
            Image(systemName: model.isEnvironmentRunning ? "flask.fill" : "flask")
        }
        .menuBarExtraStyle(.menu)
    }
}
