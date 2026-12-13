import AppKit
import SwiftUI

/// Aparência do app: igual ao sistema, clara ou escura.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Automático (igual ao sistema)"
        case .light: return "Claro"
        case .dark: return "Escuro"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    /// Aplica no app inteiro (janelas, Ajustes, painéis). nil segue o macOS.
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Menu da barra de ferramentas, ao lado do +, para trocar entre automático, claro e escuro.
struct AppearanceMenu: View {
    @AppStorage(AppearanceMode.storageKey) private var mode: AppearanceMode = .system

    var body: some View {
        Menu {
            Picker("Aparência", selection: $mode) {
                ForEach(AppearanceMode.allCases) { option in
                    Label(option.title, systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Aparência", systemImage: mode.symbol)
        }
        .help("Aparência: automático, claro ou escuro")
        .onAppear { mode.apply() }
        .onChange(of: mode) { _, newValue in newValue.apply() }
    }
}
