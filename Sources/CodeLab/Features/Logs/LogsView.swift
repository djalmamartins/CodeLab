import SwiftUI
import CodeLabCore

struct LogsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selected = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Logs")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Read the latest Apache and MariaDB errors without leaving CodeLab.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $selected) {
                    Text("Apache").tag(0)
                    Text("MariaDB").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                Button {
                    Task { await appState.refreshLogs() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            .padding(20)

            ScrollView([.horizontal, .vertical]) {
                Text(selected == 0 ? appState.runtimeLogs.apache : appState.runtimeLogs.mariaDB)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(16)
            }
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Color.codeLabBackground)
        .task { await appState.refreshLogs() }
    }
}
