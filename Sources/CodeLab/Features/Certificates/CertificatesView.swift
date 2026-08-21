import SwiftUI
import CodeLabCore

struct CertificatesView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Certificates SSL")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Inspect the local CA and project HTTPS certificates.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await appState.refreshCertificates() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 16) {
                    infoCard(
                        "mkcert",
                        appState.certificateEnvironment.mkcertInstalled ? "Installed" : "Missing",
                        appState.certificateEnvironment.mkcertInstalled
                    )
                    infoCard(
                        "Local CA",
                        appState.certificateEnvironment.rootCAExists ? "Found" : "Missing",
                        appState.certificateEnvironment.rootCAExists
                    )
                }

                if let root = appState.certificateEnvironment.caRoot {
                    Text("CA Root: \(root)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 0) {
                    HStack {
                        Text("Project certificates").font(.headline)
                        Spacer()
                        Text("\(appState.projectCertificates.count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)

                    Divider().overlay(Color.white.opacity(0.06))

                    ForEach(appState.projectCertificates) { cert in
                        HStack(spacing: 12) {
                            Image(systemName: cert.certificateExists && cert.keyExists ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                                .foregroundStyle(cert.certificateExists && cert.keyExists ? Color.codeLabGreen : Color.orange)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(cert.projectName).fontWeight(.semibold)
                                Text(cert.domain).font(.caption).foregroundStyle(Color.codeLabPurple)
                            }
                            Spacer()
                            Text(cert.certificateExists && cert.keyExists ? "Certificate + key" : "Missing files")
                                .font(.caption)
                                .foregroundStyle(cert.certificateExists && cert.keyExists ? Color.codeLabGreen : Color.orange)
                            if let project = appState.projects.first(where: { $0.name == cert.projectName }) {
                                Button {
                                    Task { await appState.regenerateHTTPS(project) }
                                } label: {
                                    Label("Regenerate", systemImage: "arrow.clockwise.shield")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        Divider().overlay(Color.white.opacity(0.05))
                    }
                }
                .codeLabCard()

                Text("A certificate existing on disk is not enough. Use Project Doctor to verify DNS, Apache VirtualHost and a trusted HTTPS request end-to-end.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .task { await appState.refreshCertificates() }
    }

    private func infoCard(_ title: String, _ value: String, _ ok: Bool) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Color.codeLabGreen : Color.red)
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(value).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .codeLabCard()
    }
}
