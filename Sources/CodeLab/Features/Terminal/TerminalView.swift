import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct TerminalView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ToolProjectView(
            title: "Terminal",
            subtitle: "Open Terminal directly in a project folder.",
            icon: "terminal",
            actionTitle: "Open Terminal"
        ) { project in
            openTerminal(project.rootPath)
        }
    }

    private func openTerminal(_ path: String) {
        #if canImport(AppKit)
        let script = """
        tell application "Terminal"
            activate
            do script "cd " & quoted form of "\(path)"
        end tell
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
        #endif
    }
}

struct ToolProjectView: View {
    @EnvironmentObject private var appState: AppState
    let title: String
    let subtitle: String
    let icon: String
    let actionTitle: String
    let action: (LocalProject) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 28, weight: .bold, design: .rounded))
                    Text(subtitle).foregroundStyle(.secondary)
                }

                ForEach(appState.projects) { project in
                    HStack(spacing: 14) {
                        Image(systemName: icon)
                            .frame(width: 38, height: 38)
                            .background(Color.codeLabPurple.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(project.name).fontWeight(.semibold)
                            Text(project.rootPath)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(actionTitle) { action(project) }
                            .buttonStyle(.bordered)
                    }
                    .padding(16)
                    .codeLabCard()
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
    }
}
