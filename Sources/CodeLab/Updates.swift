import AppKit
import CodeLabCore
import SwiftUI

/// Estado das atualizações. Fica fora do AppModel para não misturar com o ambiente e os projetos.
@MainActor
@Observable
final class UpdateModel {
    static let autoCheckKey = "updates.autoCheck"
    /// Intervalo entre as checagens automáticas enquanto o app está aberto.
    static let interval: Duration = .seconds(6 * 60 * 60)

    let current = AppVersion(CodeLabVersion.current)!
    var available: ReleaseInfo?
    var showingSheet = false
    var checking = false
    var installing: String?
    var errorMessage: String?
    /// Resultado de uma checagem pedida pelo usuário ("Está atualizado").
    var lastResult: String?

    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey) }
    }

    /// Checa ao abrir e depois a cada 6 horas, enquanto a opção estiver ligada.
    func runPeriodicChecks() async {
        try? await Task.sleep(for: .seconds(5))
        while !Task.isCancelled {
            if autoCheck { await check(userInitiated: false) }
            try? await Task.sleep(for: Self.interval)
        }
    }

    func check(userInitiated: Bool) async {
        guard !checking, installing == nil else { return }
        checking = true
        defer { checking = false }
        if userInitiated { errorMessage = nil; lastResult = nil }
        do {
            let update = try await UpdateChecker().availableUpdate(current: current)
            available = update
            if update != nil {
                if userInitiated { showingSheet = true }
            } else if userInitiated {
                lastResult = "Você está com a versão mais nova (\(current))."
                showingSheet = true
            }
        } catch {
            // Sem internet numa checagem automática não é erro para mostrar.
            if userInitiated {
                errorMessage = error.localizedDescription
                showingSheet = true
            }
        }
    }

    /// Baixa, confere e troca o app; o CodeLab fecha e reabre já na versão nova.
    func install() async {
        guard let release = available, installing == nil else { return }
        errorMessage = nil
        installing = "Preparando…"
        let installer = UpdateInstaller(installedApp: Bundle.main.bundleURL)
        do {
            let script = try await installer.prepare(release) { step in
                Task { @MainActor in self.installing = step }
            }
            installing = "Reabrindo o CodeLab…"
            try installer.launch(script)
            // Com a janela de atualização aberta (folha modal), o terminate pode ser ignorado e o app
            // não fecha: fecha as folhas antes e, se ainda assim continuar aberto, sai na marra.
            for window in NSApp.windows {
                if let sheet = window.attachedSheet { window.endSheet(sheet) }
            }
            NSApp.terminate(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
        } catch {
            installing = nil
            errorMessage = error.localizedDescription
        }
    }
}

/// Janela com as novidades da versão e o botão Atualizar.
struct UpdateSheet: View {
    @Environment(UpdateModel.self) private var updates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline).font(.title3.weight(.semibold))
                    Text("Você tem a versão \(updates.current.description).")
                        .foregroundStyle(.secondary)
                }
            }

            if let release = updates.available {
                ScrollView {
                    Text(notes(release))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(minHeight: 120, maxHeight: 260)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

                Text("Seus sites continuam no ar: só o app é trocado. Se a versão nova mudar a configuração do Docker, o CodeLab avisa para você reiniciar o ambiente quando quiser.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if let result = updates.lastResult {
                Text(result)
            }

            if let error = updates.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            HStack {
                if let release = updates.available {
                    Button("Ver no GitHub") { NSWorkspace.shared.open(release.pageURL) }
                }
                Spacer()
                if let step = updates.installing {
                    ProgressView().controlSize(.small)
                    Text(step).foregroundStyle(.secondary)
                } else if updates.available != nil {
                    Button("Agora não") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Atualizar") { Task { await updates.install() } }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.glassProminent)
                } else {
                    Button("OK") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
        .interactiveDismissDisabled(updates.installing != nil)
    }

    private var headline: String {
        if let release = updates.available { return "\(release.title) está disponível" }
        return updates.errorMessage == nil ? "CodeLab está atualizado" : "Não foi possível procurar atualizações"
    }

    private func notes(_ release: ReleaseInfo) -> AttributedString {
        let text = release.notes.isEmpty ? "Sem notas para esta versão." : release.notes
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Faixa discreta no rodapé quando há versão nova.
struct UpdateBanner: View {
    @Environment(UpdateModel.self) private var updates

    var body: some View {
        if let release = updates.available, !updates.showingSheet {
            Button {
                updates.showingSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
                    Text("\(release.title) está disponível")
                    Spacer(minLength: 0)
                    Text("Ver novidades").foregroundStyle(.tint)
                }
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 640, alignment: .leading)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(Color.accentColor.opacity(0.12)), in: .capsule)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
