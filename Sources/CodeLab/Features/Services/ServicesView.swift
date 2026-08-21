import SwiftUI
import CodeLabCore

struct ServicesView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Services")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Control and verify the XAMPP web stack independently.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await appState.refreshRuntimeStatuses() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }

                HStack(alignment: .top, spacing: 16) {
                    ForEach(RuntimeService.allCases) { service in
                        RuntimeServiceCard(service: service)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Runtime policy").font(.headline)
                    Text("CodeLab controls Apache and MariaDB separately. Project/SSL/VirtualHost changes should restart Apache only; database operations should not stop the web server. ProFTPD is never restarted by project operations.")
                        .foregroundStyle(.secondary)
                    if let message = appState.serviceActionMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .codeLabCard()
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
    }
}

private struct RuntimeServiceCard: View {
    @EnvironmentObject private var appState: AppState
    let service: RuntimeService

    private var status: RuntimeServiceStatus? {
        appState.runtimeStatuses.first { $0.service == service }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.18))
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(service.rawValue).font(.headline)
                    HStack(spacing: 6) {
                        Circle()
                            .fill((status?.running ?? false) ? Color.codeLabGreen : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(status?.running == true ? "Running" : "Stopped")
                            .foregroundStyle(status?.running == true ? Color.codeLabGreen : Color.orange)
                    }
                    .font(.caption.weight(.semibold))
                }
                Spacer()
            }

            if let status {
                detail("PID", status.pid.map(String.init) ?? "—")
                detail("Ports", status.ports.isEmpty ? "—" : status.ports.map(String.init).joined(separator: ", "))
            }

            HStack {
                Button("Start") {
                    Task { await appState.controlRuntime(service, action: "start") }
                }
                .disabled(appState.runtimeActionService != nil || status?.running == true)

                Button("Stop") {
                    Task { await appState.controlRuntime(service, action: "stop") }
                }
                .disabled(appState.runtimeActionService != nil || status?.running != true)

                Button {
                    Task { await appState.controlRuntime(service, action: "restart") }
                } label: {
                    Label(
                        appState.runtimeActionService == service ? "Working…" : "Restart",
                        systemImage: "arrow.clockwise"
                    )
                }
                .disabled(appState.runtimeActionService != nil)
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 215, alignment: .topLeading)
        .codeLabCard()
    }

    private var icon: String {
        service == .apache ? "globe" : "cylinder.fill"
    }

    private var tint: Color {
        service == .apache ? Color.codeLabOrange : .blue
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .font(.caption)
    }
}
