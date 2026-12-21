import CodeLabCore
import SwiftUI

/// Ajustes › Rede local: liga o compartilhamento, mostra o código de pareamento e os computadores pareados.
struct NetworkShareSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Compartilhar projetos na rede", isOn: Binding(
                get: { model.settings.isLANSharingEnabled },
                set: { newValue in Task { await model.setLANSharing(newValue) } }
            ))
            .disabled(model.activity != nil)

            if model.settings.isLANSharingEnabled {
                LabeledContent(model.lanAddresses.count > 1 ? "Endereços deste Mac" : "Endereço deste Mac",
                               value: model.lanAddresses.isEmpty ? "Sem rede local agora"
                                : model.lanAddresses.map { LANAddress.isTailscale($0) ? "\($0) (Tailscale, para parear de fora)" : $0 }.joined(separator: ", "))
                if !model.lanAddresses.contains(where: LANAddress.isTailscale) {
                    Text("Para abrir os projetos de fora de casa, instale o Tailscale neste Mac e no outro computador, com a mesma conta. O endereço 100.x dele aparece aqui.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Projetos liberados") {
                    let shared = model.projects.filter(\.isSharedOnLAN).map(\.name)
                    Text(shared.isEmpty ? "Nenhum. Libere na tela de cada projeto." : shared.joined(separator: ", "))
                        .foregroundStyle(shared.isEmpty ? .secondary : .primary)
                }
                if let blocked = model.lanBlocked {
                    Label(blocked, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                if let problem = model.lanServerProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                pairing
                ForEach(model.lanDevices) { device in
                    LabeledContent {
                        Button("Remover", role: .destructive) { model.removeDevice(device) }
                    } label: {
                        Text(device.name)
                        Text(lastSeen(device)).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Rede local")
        } footer: {
            Text("Outros computadores da mesma rede (Wi-Fi ou cabo) abrem os projetos liberados com o CodeLab Connect. Libere cada projeto na tela dele. phpMyAdmin, Mailpit, o banco e os projetos não liberados continuam só neste Mac. Fora desta rede, nada fica acessível.")
                .foregroundStyle(.secondary)
        }
        .task {
            while !Task.isCancelled {
                model.refreshLAN()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder
    private var pairing: some View {
        if let code = model.lanCode {
            LabeledContent {
                Button("Cancelar") { model.cancelPairingCode() }
            } label: {
                Text("\(code.code.prefix(3)) \(code.code.suffix(3))")
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                Text("Digite este código no CodeLab Connect do outro computador. Vale até \(code.expiresAt.formatted(date: .omitted, time: .shortened)), para um computador.")
                    .foregroundStyle(.secondary)
            }
        } else {
            LabeledContent("Computadores pareados") {
                Button("Parear um computador…") { model.newPairingCode() }
            }
        }
    }

    private func lastSeen(_ device: PairedDevice) -> String {
        guard let seen = device.lastSeen else { return "Ainda não conectou" }
        let ago = seen.formatted(.relative(presentation: .named))
        return device.lastAddress.map { "\($0) · \(ago)" } ?? ago
    }
}
