import SwiftUI
import CodeLabCore

struct SettingsView: View {
    @AppStorage("localDomainSuffix") private var localDomainSuffix = ".lab"
    @AppStorage("databaseSuffix") private var databaseSuffix = "_db"
    @AppStorage("httpsByDefault") private var httpsByDefault = true
    @AppStorage("gitByDefault") private var gitByDefault = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 28, weight: .bold, design: .rounded))
                Text("CodeLab defaults for every new local project.").foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 16) {
                    Text("Local Development").font(.headline)
                    settingField("Domain suffix", text: $localDomainSuffix)
                    settingField("Database suffix", text: $databaseSuffix)
                    Toggle("HTTPS by default", isOn: $httpsByDefault)
                    Toggle("Initialize Git by default", isOn: $gitByDefault)
                }
                .padding(18)
                .codeLabCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Preview").font(.headline)
                    LabeledContent("Project", value: "organic")
                    LabeledContent("URL", value: "https://organic\(localDomainSuffix)")
                    LabeledContent("Database", value: "organic\(databaseSuffix)")
                }
                .padding(18)
                .codeLabCard()
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
        .frame(minWidth: 560, minHeight: 420)
    }

    private func settingField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .padding(10)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        }
    }
}
