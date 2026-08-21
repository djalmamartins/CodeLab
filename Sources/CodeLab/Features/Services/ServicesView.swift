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
                        Text("Control XAMPP services and identify port conflicts separately.")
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

                conflictPanel

                VStack(alignment: .leading, spacing: 9) {
                    Text("Runtime policy")
                        .font(.headline)

                    Text("Running/Stopped refers only to the detected XAMPP service. If another Apache, nginx, MySQL or MariaDB process owns ports 80, 443 or 3306, CodeLab shows it as a port conflict instead of pretending XAMPP is running.")
                        .foregroundStyle(.secondary)

                    Text("Stop and Restart never use killall/pkill and never terminate unrelated services.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let message = appState.serviceActionMessage {
                        Text(message)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)
                    }
                }
                .padding(18)
                .codeLabCard()
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .task {
            await appState.refreshRuntimeStatuses()
        }
    }

    @ViewBuilder
    private var conflictPanel: some View {
        let conflicts = appState.runtimeStatuses.flatMap { status in
            status.conflictingPorts.map { (status.service, $0) }
        }

        if !conflicts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Port Conflicts")
                        .font(.headline)
                    Spacer()
                    Text("\(conflicts.count)")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }

                ForEach(Array(conflicts.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 10) {
                        Text(":\(item.1.port)")
                            .font(.caption.monospaced().bold())
                            .foregroundStyle(.orange)
                            .frame(width: 48, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.1.processName ?? "Unknown process")
                                .font(.caption.weight(.semibold))

                            Text(
                                item.1.command
                                ?? "PID \(item.1.pid.map(String.init) ?? "unknown")"
                            )
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        }

                        Spacer()

                        Text("Not XAMPP")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    .padding(10)
                    .background(
                        Color.orange.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                }
            }
            .padding(16)
            .codeLabCard()
        }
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
                    Text(service.rawValue)
                        .font(.headline)

                    HStack(spacing: 6) {
                        Circle()
                            .fill((status?.running ?? false) ? Color.codeLabGreen : Color.orange)
                            .frame(width: 7, height: 7)

                        Text(status?.running == true ? "Running" : "Stopped")
                            .foregroundStyle(
                                status?.running == true ? Color.codeLabGreen : Color.orange
                            )
                    }
                    .font(.caption.weight(.semibold))
                }

                Spacer()

                if status?.hasConflict == true {
                    Label("Conflict", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }

            if let status {
                detail("XAMPP controller", status.controllerRunning ? "Running" : "Stopped")
                detail("XAMPP PID", status.pid.map(String.init) ?? "—")
                detail(
                    "XAMPP ports",
                    status.ports.isEmpty
                        ? "—"
                        : status.ports.map { ":\($0)" }.joined(separator: " ")
                )

                ForEach(status.portOwners) { owner in
                    portDetail(owner)
                }
            }

            HStack {
                Button("Start") {
                    Task {
                        await appState.controlRuntime(service, action: "start")
                    }
                }
                .disabled(
                    appState.runtimeActionService != nil
                    || status?.running == true
                )

                Button("Stop") {
                    Task {
                        await appState.controlRuntime(service, action: "stop")
                    }
                }
                .disabled(
                    appState.runtimeActionService != nil
                    || status?.running != true
                )

                Button {
                    Task {
                        await appState.controlRuntime(service, action: "restart")
                    }
                } label: {
                    Label(
                        appState.runtimeActionService == service
                            ? "Working…"
                            : "Restart",
                        systemImage: "arrow.clockwise"
                    )
                }
                .disabled(appState.runtimeActionService != nil)
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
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
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.caption)
    }

    private func portDetail(_ owner: RuntimePortOwner) -> some View {
        HStack(spacing: 8) {
            Text(":\(owner.port)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            Spacer()

            if !owner.listening {
                Text("Free")
                    .foregroundStyle(Color.codeLabGreen)
            } else if owner.belongsToXAMPP {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.codeLabGreen)
                        .frame(width: 6, height: 6)
                    Text(owner.processName ?? "XAMPP")
                        .foregroundStyle(Color.codeLabGreen)
                }
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(owner.processName ?? "Occupied")
                }
                .foregroundStyle(.orange)
            }
        }
        .font(.caption.weight(.medium))
    }
}
