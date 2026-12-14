import CodeLabCore
import SwiftUI

/// Primeira abertura: confere o que o CodeLab precisa e instala o que faltar, com a permissão do usuário.
struct PrepareMacView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "checklist")
                    .font(.system(size: 30))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preparar este Mac").font(.title2.weight(.semibold))
                    Text(model.prerequisites.isComplete
                         ? "Tudo pronto. O CodeLab já pode rodar os seus projetos."
                         : "O CodeLab precisa destas ferramentas. Nada é instalado sem você clicar.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(Prerequisite.allCases.enumerated()), id: \.element) { index, item in
                    if index > 0 { Divider().padding(.leading, 52) }
                    PrerequisiteRow(item: item)
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 16))

            if model.prerequisites.missing.contains(where: { !$0.installsInBackground }) {
                Text("Homebrew e Docker Desktop pedem a sua senha de administrador, então a instalação abre no Terminal. Quando terminar, clique em Verificar de novo.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Verificar de novo", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                Spacer()
                Button(model.prerequisites.isComplete ? "Fechar" : "Depois") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !model.prerequisites.isComplete {
                    Button("Instalar o que falta") { Task { await model.installMissingTools() } }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .buttonStyle(.glass)
            .disabled(model.activity != nil)

            if let activity = model.activity {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(activity).foregroundStyle(.secondary)
                }
            } else if let error = model.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red).lineLimit(4)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

/// Uma ferramenta: instalada, parada (Docker fechado) ou faltando, com a ação certa.
struct PrerequisiteRow: View {
    @Environment(AppModel.self) private var model
    let item: Prerequisite

    private var installed: Bool { model.prerequisites.installed.contains(item) }
    private var dockerStopped: Bool { item == .docker && installed && model.prerequisites.dockerInstalledButStopped }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: installed && !dockerStopped ? "checkmark.circle.fill" : (dockerStopped ? "pause.circle.fill" : "circle.dashed"))
                .font(.title2)
                .foregroundStyle(installed && !dockerStopped ? Color.green : (dockerStopped ? Color.orange : Color.secondary))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline)
                Text(dockerStopped ? "Instalado, mas fechado. Abra para o ambiente rodar." : item.purpose)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if dockerStopped {
                Button("Abrir Docker") { model.openDocker() }
            } else if !installed {
                Button("Instalar") { Task { await model.install(item) } }
            }
        }
        .buttonStyle(.glass)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
