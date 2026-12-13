import AppKit
import CodeLabCore
import SwiftUI

struct EnvironmentView: View {
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 14)]

    var body: some View {
        // A ScrollView ocupa a janela toda (barra de rolagem sempre na borda direita);
        // o conteúdo se reorganiza conforme a largura.
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if !model.dockerRunning {
                    dockerMissing
                } else {
                    servicesGrid
                }
                // Em telas largas, configuração e ferramentas lado a lado; em janelas estreitas, uma embaixo da outra.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        setupChecklist.frame(minWidth: 520, maxWidth: .infinity, alignment: .topLeading)
                        shortcuts.frame(minWidth: 420, maxWidth: .infinity, alignment: .topLeading)
                    }
                    VStack(alignment: .leading, spacing: 28) {
                        setupChecklist
                        shortcuts
                    }
                }
                if model.dockerRunning { DockerEnvironmentsSection() }
            }
            .padding(28)
            .frame(maxWidth: 1600, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.automatic)
        .navigationTitle("Ambiente")
        .task { await model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ambiente local")
                    .font(.largeTitle.weight(.semibold))
                Text(model.isEnvironmentRunning
                     ? "Rodando. Os sites .lab respondem só neste Mac."
                     : "Parado. Inicie para os sites .lab responderem.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    if model.isEnvironmentRunning {
                        Button("Reiniciar", systemImage: "arrow.clockwise") { Task { await model.restartEnvironment() } }
                            .buttonStyle(.glass)
                        Button("Parar", systemImage: "stop.fill") { Task { await model.stopEnvironment() } }
                            .buttonStyle(.glass)
                    } else {
                        Button("Iniciar", systemImage: "play.fill") { Task { await model.startEnvironment() } }
                            .buttonStyle(.glassProminent)
                            .disabled(!model.dockerRunning)
                    }
                }
                .controlSize(.large)
                .disabled(model.activity != nil)
            }
        }
    }

    private var dockerMissing: some View {
        HStack(spacing: 16) {
            Image(systemName: "shippingbox")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("O Docker não está rodando").font(.headline)
                Text("Abra o Docker Desktop (ou o OrbStack). Se ainda não tiver, instale a versão para Apple Silicon.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Baixar Docker Desktop") { model.openURL("https://www.docker.com/products/docker-desktop/") }
                .buttonStyle(.glass)
            Button("Verificar de novo", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                .buttonStyle(.glass)
        }
        .padding(20)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
    }

    private var servicesGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Serviços").font(.title3.weight(.semibold))
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(DockerEnvironment.services, id: \.self) { name in
                    ServiceTile(name: name, status: model.services.first { $0.service == name })
                }
            }
        }
    }

    private var setupChecklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Configuração do Mac").font(.title3.weight(.semibold))
            VStack(spacing: 0) {
                SetupRow(
                    done: model.dockerRunning,
                    title: "Docker",
                    detail: "Roda Apache, PHP, MariaDB e o DNS local."
                ) {
                    EmptyView()
                }
                Divider().padding(.leading, 52)
                SetupRow(
                    done: model.dnsConfigured,
                    title: "Domínios .lab",
                    detail: "O macOS pergunta só os domínios .lab ao DNS do CodeLab, que responde 127.0.0.1. Pede a senha uma vez."
                ) {
                    Button("Configurar") { Task { await model.configureDNS() } }
                }
                Divider().padding(.leading, 52)
                SetupRow(
                    done: model.mkcertInstalled,
                    title: "mkcert",
                    detail: "Gera os certificados HTTPS. Instale no Terminal com: brew install mkcert"
                ) {
                    Button("Copiar comando") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("brew install mkcert", forType: .string)
                    }
                }
                Divider().padding(.leading, 52)
                SetupRow(
                    done: model.certificateAuthorityTrusted,
                    title: "HTTPS confiável",
                    detail: "Faz o Safari e o Chrome confiarem nos certificados locais. Pede a senha uma vez."
                ) {
                    Button("Configurar") { Task { await model.trustCertificates() } }
                        .disabled(!model.mkcertInstalled)
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 20))
        }
        .buttonStyle(.glass)
        .disabled(model.activity != nil)
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ferramentas").font(.title3.weight(.semibold))
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button("phpMyAdmin", systemImage: "cylinder.split.1x2") { model.openURL(serviceURL("phpmyadmin.lab")) }
                    Button("E-mails (Mailpit)", systemImage: "envelope") { model.openURL(serviceURL("mail.lab")) }
                    Button("Pasta do ambiente", systemImage: "folder") { model.openInFinder(model.service.paths.environmentDirectory) }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(!model.isEnvironmentRunning)
            }
            Text("Banco de dados: host db (dentro do PHP) ou 127.0.0.1:\(model.settings.dbPort) (apps do Mac), usuário root, senha \(model.settings.dbRootPassword).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private func serviceURL(_ host: String) -> String {
        Project.address(host: host, secure: model.certificateAuthorityTrusted, httpPort: model.settings.httpPort, httpsPort: model.settings.httpsPort)
    }
}

private struct ServiceTile: View {
    let name: String
    let status: ServiceStatus?

    private var info: (title: String, symbol: String) {
        switch name {
        case "httpd": return ("Apache", "server.rack")
        case "php81": return ("PHP 8.1", "chevron.left.forwardslash.chevron.right")
        case "php82": return ("PHP 8.2", "chevron.left.forwardslash.chevron.right")
        case "php83": return ("PHP 8.3", "chevron.left.forwardslash.chevron.right")
        case "php84": return ("PHP 8.4", "chevron.left.forwardslash.chevron.right")
        case "db": return ("MariaDB", "cylinder.split.1x2")
        case "phpmyadmin": return ("phpMyAdmin", "tablecells")
        case "mailpit": return ("Mailpit", "envelope")
        case "dns": return ("DNS .lab", "network")
        default: return (name, "shippingbox")
        }
    }

    var body: some View {
        let running = status?.isRunning ?? false
        HStack(spacing: 12) {
            Image(systemName: info.symbol)
                .font(.title2)
                .foregroundStyle(running ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(running ? Color.green : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(status?.status ?? "Parado")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }
}

private struct SetupRow<Action: View>: View {
    let done: Bool
    let title: String
    let detail: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title2)
                .foregroundStyle(done ? Color.green : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !done { action() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// Todos os ambientes docker compose do Mac, com botão para ligar e desligar (sem apagar nada).
private struct DockerEnvironmentsSection: View {
    @Environment(AppModel.self) private var model
    @State private var pendingStop: ComposeProject?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ambientes no Docker").font(.title3.weight(.semibold))
            Text("Tudo o que roda no Docker deste Mac. Parar não apaga containers nem dados.")
                .font(.callout)
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(model.composeProjects.enumerated()), id: \.element.id) { index, env in
                    if index > 0 { Divider().padding(.leading, 52) }
                    row(env)
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 20))
        }
        .confirmationDialog("Parar \(pendingStop?.name ?? "")?", isPresented: Binding(get: { pendingStop != nil }, set: { if !$0 { pendingStop = nil } })) {
            Button("Parar", role: .destructive) {
                if let env = pendingStop { Task { await model.setComposeProject(env.name, running: false) } }
            }
        } message: {
            Text("Os sites desse ambiente saem do ar até você ligar de novo. Nenhum dado é apagado.")
        }
    }

    private func row(_ env: ComposeProject) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(env.containers) { container in
                    HStack(spacing: 8) {
                        Circle().fill(container.isRunning ? Color.green : Color.secondary).frame(width: 7, height: 7)
                        Text(container.name).font(.callout.monospaced())
                        Text(container.status).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(container.ports).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: env.name == "codelab" ? "sparkles" : "shippingbox")
                    .font(.title3)
                    .foregroundStyle(env.isRunning ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(env.name).font(.headline)
                    Text("\(env.runningCount) de \(env.containers.count) rodando" + (env.workingDirectory.map { " · \($0)" } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if env.name != "(avulsos)" && env.name != "codelab" {
                    if env.isRunning {
                        Button("Parar") { pendingStop = env }
                    } else {
                        Button("Ligar") { Task { await model.setComposeProject(env.name, running: true) } }
                    }
                }
            }
        }
        .buttonStyle(.glass)
        .disabled(model.activity != nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
