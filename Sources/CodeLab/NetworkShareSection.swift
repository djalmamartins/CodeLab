import CodeLabCore
import SwiftUI

/// Ajustes › Rede local: liga o compartilhamento, mostra o código de pareamento e os computadores pareados.
struct NetworkShareSection: View {
    @Environment(AppModel.self) private var model
    @State private var controlURL = ""
    @State private var controlURLInvalid = false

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
                remote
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
            Text("Outros computadores da mesma rede (Wi-Fi ou cabo) abrem os projetos liberados com o CodeLab Connect. Libere cada projeto na tela dele. phpMyAdmin, Mailpit, o banco e os projetos não liberados continuam só neste Mac. Fora desta rede, só com o acesso remoto ligado e na mesma conta.")
                .foregroundStyle(.secondary)
        }
        .task {
            while !Task.isCancelled {
                model.refreshLAN()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Acesso de fora da rede: ligar, entrar na conta e, para quem tem, o servidor próprio.
    @ViewBuilder
    private var remote: some View {
        Toggle(isOn: Binding(
            get: { model.settings.remoteAccess == true },
            set: { model.setRemoteAccess($0) }
        )) {
            Text("Acesso remoto")
            Text("Abre os projetos liberados de qualquer lugar, com conexão criptografada e sem abrir portas no roteador. Usa a tecnologia do Tailscale, já incluída no CodeLab.")
                .foregroundStyle(.secondary)
        }
        if model.settings.isRemoteAccessEnabled {
            remoteState
            DisclosureGroup("Servidor próprio (Headscale)") {
                HStack {
                    TextField("Endereço", text: $controlURL, prompt: Text("https://headscale.exemplo.com"))
                        .onSubmit(applyControlURL)
                    Button("Aplicar", action: applyControlURL)
                }
                Text(controlURLInvalid ? "Digite o endereço completo, começando com https://."
                     : "Deixe vazio para usar uma conta Tailscale. O CodeLab Connect usa o mesmo servidor sozinho.")
                    .font(.callout)
                    .foregroundStyle(controlURLInvalid ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
            .onAppear { controlURL = model.settings.remoteControlURL ?? "" }
        }
    }

    @ViewBuilder
    private var remoteState: some View {
        let status = model.remoteStatus
        switch status.state {
        case .off, .starting:
            LabeledContent("Situação") { Text("Conectando…").foregroundStyle(.secondary) }
        case .login:
            LabeledContent {
                Button("Entrar na conta…") {
                    if let url = status.loginURL { NSWorkspace.shared.open(url) }
                }
            } label: {
                Text("Falta entrar na conta")
                Text("Só na primeira vez. No outro computador, use a mesma conta.").foregroundStyle(.secondary)
            }
        case .approval:
            Label("O administrador da conta precisa aprovar este Mac no painel do Tailscale.", systemImage: "hourglass")
        case .running:
            LabeledContent {
                Button("Sair da conta") { model.logoutRemoteAccess() }
            } label: {
                Label("Conectado", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Text([status.network, status.address].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        case .error:
            Label(status.error ?? "O acesso remoto não conectou. Tentando de novo…", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private func applyControlURL() {
        controlURLInvalid = !model.setRemoteControlURL(controlURL)
        if !controlURLInvalid { controlURL = model.settings.remoteControlURL ?? "" }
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
        // O acesso remoto chega por dentro deste Mac (127.0.0.1).
        return device.lastAddress.map { "\($0 == "127.0.0.1" ? "acesso remoto" : $0) · \(ago)" } ?? ago
    }
}
