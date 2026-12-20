import AppKit

/// Fecha o CodeLab de verdade. Com uma folha aberta (atualização, novo projeto…) ou um alerta, o
/// `NSApp.terminate` pode ser ignorado pelo macOS e o app fica aberto: por isso fecha as folhas antes
/// e, se ainda assim continuar aberto, sai depois de alguns segundos. O Docker não depende do app,
/// então os sites seguem no ar.
@MainActor
enum AppQuit {
    static func now(fallbackAfter seconds: Double = 2) {
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        if NSApp.modalWindow != nil { NSApp.abortModal() }
        NSApp.terminate(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    }
}
