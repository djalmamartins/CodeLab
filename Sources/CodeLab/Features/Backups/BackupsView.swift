import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct BackupsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var restoreCandidate: BackupSnapshot?
    @State private var deleteCandidate: BackupSnapshot?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                protectionSummary
                snapshots

                if let message = appState.backupMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .task { await appState.refreshBackups() }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(
                get: { restoreCandidate != nil },
                set: { if !$0 { restoreCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Restore Backup") {
                guard let snapshot = restoreCandidate else { return }
                restoreCandidate = nil
                Task { await appState.restoreBackup(snapshot) }
            }
            Button("Cancel", role: .cancel) {
                restoreCandidate = nil
            }
        } message: {
            Text("CodeLab will create a new safety snapshot before restoring. Project source code and databases are not overwritten by this operation.")
        }
        .confirmationDialog(
            "Delete this backup?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Backup", role: .destructive) {
                guard let snapshot = deleteCandidate else { return }
                deleteCandidate = nil
                Task { await appState.deleteBackup(snapshot) }
            }
            Button("Cancel", role: .cancel) {
                deleteCandidate = nil
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Backups & Restore")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("Protect CodeLab-managed configuration before risky changes.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await appState.createBackup() }
            } label: {
                if appState.backupWorking {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Create Backup", systemImage: "plus")
                }
            }
            .buttonStyle(CodeLabGradientButtonStyle())
            .disabled(appState.backupWorking)
        }
    }

    private var protectionSummary: some View {
        HStack(spacing: 12) {
            summary(
                "Snapshots",
                "\(appState.backupSnapshots.count)",
                "externaldrive.badge.timemachine",
                .codeLabPurple
            )

            summary(
                "Protected",
                "Apache",
                "server.rack",
                .codeLabBlue
            )

            summary(
                "Project config",
                ".codelab + .htaccess",
                "doc.badge.gearshape",
                .codeLabGreen
            )

            summary(
                "Certificates",
                "Included per project",
                "checkmark.shield",
                .orange
            )
        }
    }

    private var snapshots: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Snapshots")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await appState.refreshBackups() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(16)

            Divider().overlay(Color.white.opacity(0.06))

            if appState.backupSnapshots.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.timemachine")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("No backups yet")
                        .font(.headline)
                    Text("CodeLab will also create automatic snapshots before protected configuration changes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(appState.backupSnapshots) { snapshot in
                    snapshotRow(snapshot)

                    if snapshot.id != appState.backupSnapshots.last?.id {
                        Divider()
                            .overlay(Color.white.opacity(0.05))
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .codeLabCard()
    }

    private func snapshotRow(_ snapshot: BackupSnapshot) -> some View {
        HStack(spacing: 13) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 18))
                .foregroundStyle(Color.codeLabPurple)
                .frame(width: 34, height: 34)
                .background(Color.codeLabPurple.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.reason)
                    .font(.system(size: 12, weight: .semibold))
                HStack(spacing: 8) {
                    Text(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened))
                    if let project = snapshot.projectName {
                        Text("•")
                        Text(project)
                    }
                    Text("•")
                    Text("\(snapshot.files.count) items")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Show") {
                #if canImport(AppKit)
                NSWorkspace.shared.activateFileViewerSelecting([
                    URL(fileURLWithPath: snapshot.directoryPath)
                ])
                #endif
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Restore") {
                restoreCandidate = snapshot
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                deleteCandidate = snapshot
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 62)
    }

    private func summary(
        _ title: String,
        _ value: String,
        _ icon: String,
        _ tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .codeLabCard()
    }
}
