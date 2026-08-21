import SwiftUI
import CodeLabCore

struct DiagnosticsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Diagnostics")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Project Doctor + protected Repair for Apache, DNS, HTTPS, database, permissions, LAN and project configuration.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await appState.runAllDoctors() }
                    } label: {
                        if appState.isRunningAllDoctors {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Checking…")
                            }
                        } else {
                            Label("Run All", systemImage: "stethoscope")
                        }
                    }
                    .buttonStyle(CodeLabGradientButtonStyle())
                    .disabled(appState.isRunningAllDoctors)
                }

                if appState.projects.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "stethoscope")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary)
                        Text("No projects detected").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                    .codeLabCard()
                } else {
                    ForEach(appState.projects) { project in
                        DiagnosticProjectCard(
                            project: project,
                            report: appState.doctorReports[project.rootPath]
                        )
                    }
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
    }
}

private struct DiagnosticProjectCard: View {
    @EnvironmentObject private var appState: AppState
    @State private var confirmRepair = false
    let project: LocalProject
    let report: ProjectDoctorReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name)
                        .font(.headline)
                    Text(project.primaryURL)
                        .font(.caption)
                        .foregroundStyle(Color.codeLabPurple)
                }

                Spacer()

                if let report {
                    Text(report.issueCount == 0 ? "Healthy" : "\(report.issueCount) issues")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(report.issueCount == 0 ? Color.codeLabGreen : Color.orange)
                } else {
                    Text("Not checked")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await appState.runDoctor(project) }
                } label: {
                    Label(
                        appState.doctorProjectID == project.id ? "Checking…" : "Run",
                        systemImage: "play.fill"
                    )
                }
                .buttonStyle(.bordered)
                .disabled(appState.doctorProjectID != nil || appState.isRunningAllDoctors)

                if let report, report.issueCount > 0 {
                    Button {
                        confirmRepair = true
                    } label: {
                        if appState.repairWorkingProjectID == project.id {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Repairing…")
                            }
                        } else {
                            Label("Repair", systemImage: "wrench.and.screwdriver.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appState.repairWorkingProjectID != nil)
                }
            }

            if let report {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8)], spacing: 8) {
                    ForEach(report.checks) { check in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: symbol(check.status))
                                .foregroundStyle(tint(check.status))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(check.name)
                                    .font(.caption.weight(.semibold))
                                Text(check.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                        }
                        .padding(9)
                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            } else {
                Text("Run Project Doctor to verify the complete local environment.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let result = appState.repairResults[project.rootPath] {
                Divider().overlay(Color.white.opacity(0.06))

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Last Repair")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(result.succeededCount) fixed • \(result.failedCount) unresolved")
                            .font(.caption2)
                            .foregroundStyle(result.failedCount == 0 ? Color.codeLabGreen : Color.orange)
                    }

                    ForEach(result.actions) { action in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: action.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(action.succeeded ? Color.codeLabGreen : Color.red)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(action.name)
                                    .font(.caption.weight(.semibold))
                                Text(action.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .codeLabCard()
        .confirmationDialog(
            "Repair \(project.name)?",
            isPresented: $confirmRepair,
            titleVisibility: .visible
        ) {
            Button("Run Protected Repair") {
                Task { await appState.repairProject(project) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("CodeLab creates a safety backup first, changes only CodeLab-managed configuration, preserves existing source files, and runs Project Doctor again after repair.")
        }
    }

    private func symbol(_ status: DoctorCheckStatus) -> String {
        switch status {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    private func tint(_ status: DoctorCheckStatus) -> Color {
        switch status {
        case .passed: Color.codeLabGreen
        case .warning: .orange
        case .failed: .red
        }
    }
}
