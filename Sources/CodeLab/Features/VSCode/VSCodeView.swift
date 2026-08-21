import SwiftUI
import CodeLabCore
#if canImport(AppKit)
import AppKit
#endif

struct VSCodeView: View {
    var body: some View {
        ToolProjectView(
            title: "VS Code",
            subtitle: "Open a CodeLab project in Visual Studio Code.",
            icon: "chevron.left.forwardslash.chevron.right",
            actionTitle: "Open VS Code"
        ) { project in
            openVSCode(project.rootPath)
        }
    }

    private func openVSCode(_ path: String) {
        #if canImport(AppKit)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Visual Studio Code", path]
        try? process.run()
        #endif
    }
}
