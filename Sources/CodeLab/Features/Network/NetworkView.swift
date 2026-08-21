import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
#endif

struct NetworkView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                networkSummary
                projectAccess

                if let message = appState.networkMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 2)
                }

                securityNote
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .task {
            await appState.refreshNetworkStatus()
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Network")
                    .font(.system(size: 28, weight: .bold, design: .rounded))

                Text("Test CodeLab projects on phones, tablets, PCs and other devices on the same LAN.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await appState.refreshNetworkStatus() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
        }
    }

    private var networkSummary: some View {
        HStack(spacing: 12) {
            infoCard(
                "Mac IP",
                appState.networkStatus.localIPv4 ?? "Not detected",
                "network",
                appState.networkStatus.available ? .codeLabGreen : .orange
            )

            infoCard(
                "Interface",
                appState.networkStatus.interfaceName ?? "Unknown",
                "wifi",
                .codeLabBlue
            )

            infoCard(
                "Firewall",
                firewallText,
                "shield.lefthalf.filled",
                appState.networkStatus.firewallEnabled == true ? .orange : .codeLabGreen
            )

            infoCard(
                "LAN Projects",
                "\(appState.projects.filter(\.networkEnabled).count)",
                "desktopcomputer.and.macbook",
                .codeLabPurple
            )
        }
    }

    private var projectAccess: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Project LAN Access")
                        .font(.headline)
                    Text("LAN access is disabled by default and uses a dedicated HTTP port per project.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)

            Divider().overlay(Color.white.opacity(0.06))

            if appState.projects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No projects detected")
                        .font(.headline)
                    Text("Create or integrate a project before enabling LAN access.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                ForEach(appState.projects) { project in
                    NetworkProjectRow(project: project)

                    if project.id != appState.projects.last?.id {
                        Divider()
                            .overlay(Color.white.opacity(0.05))
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .codeLabCard()
    }

    private var securityNote: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 18))
                .foregroundStyle(Color.codeLabPurple)

            VStack(alignment: .leading, spacing: 5) {
                Text("Local network only")
                    .font(.headline)

                Text("CodeLab exposes a project only after you enable it. The LAN address uses HTTP so browsers on other devices can open it without installing the mkcert CA. Do not forward CodeLab LAN ports on your router or expose them directly to the internet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if appState.networkStatus.firewallEnabled == true {
                    Text("The macOS Firewall is enabled. The first incoming connection may require you to allow XAMPP/Apache.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(16)
        .codeLabCard()
    }

    private var firewallText: String {
        switch appState.networkStatus.firewallEnabled {
        case true: "Enabled"
        case false: "Disabled"
        case nil: "Unknown"
        }
    }

    private func infoCard(
        _ title: String,
        _ value: String,
        _ icon: String,
        _ tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Spacer()
            }

            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 105, alignment: .leading)
        .codeLabCard()
    }
}

private struct NetworkProjectRow: View {
    @EnvironmentObject private var appState: AppState
    let project: LocalProject

    private var lanURL: String? {
        appState.lanURL(for: project)
    }

    private var listening: Bool {
        guard let port = project.networkPort else { return false }
        return appState.networkListeningPorts.contains(port)
    }

    private var reachable: Bool {
        guard let port = project.networkPort else { return false }
        return appState.networkReachablePorts.contains(port)
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(
                        (project.networkEnabled ? Color.codeLabGreen : Color.secondary)
                            .opacity(0.13)
                    )
                    .frame(width: 42, height: 42)

                Image(systemName: project.networkEnabled ? "wifi" : "wifi.slash")
                    .foregroundStyle(project.networkEnabled ? Color.codeLabGreen : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(project.name)
                        .font(.system(size: 13, weight: .semibold))

                    if project.networkEnabled {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(reachable ? Color.codeLabGreen : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(reachable ? "Ready" : (listening ? "HTTP issue" : "Checking"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(reachable ? Color.codeLabGreen : Color.orange)
                        }
                    }
                }

                if let lanURL {
                    Text(lanURL)
                        .font(.caption.monospaced())
                        .foregroundStyle(Color.codeLabBlue)
                } else {
                    Text(project.primaryURL)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let lanURL, project.networkEnabled {
                QRCodeView(value: lanURL)
                    .frame(width: 56, height: 56)
                    .padding(5)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 7))

                Button {
                    copy(lanURL)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    open(lanURL)
                } label: {
                    Label("Open", systemImage: "safari")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            VStack(alignment: .trailing, spacing: 4) {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { project.networkEnabled },
                        set: { enabled in
                            Task {
                                await appState.setNetworkAccess(project, enabled: enabled)
                            }
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(appState.networkWorkingProjectID != nil)

                if let port = project.networkPort {
                    Text("Port \(port)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func copy(_ value: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #endif
    }

    private func open(_ value: String) {
        #if canImport(AppKit)
        if let url = URL(string: value) {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

private struct QRCodeView: View {
    let value: String

    var body: some View {
        #if canImport(AppKit)
        if let image = makeQRCode(value) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.black)
        }
        #else
        Image(systemName: "qrcode")
            .resizable()
            .scaledToFit()
        #endif
    }

    #if canImport(AppKit)
    private func makeQRCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }

        let transformed = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()

        guard let cgImage = context.createCGImage(
            transformed,
            from: transformed.extent
        ) else {
            return nil
        }

        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
    #endif
}
