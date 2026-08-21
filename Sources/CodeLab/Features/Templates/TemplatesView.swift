import SwiftUI
import CodeLabCore

struct TemplatesView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Templates")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Choose the starter structure used by New Project.")
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                    ForEach(ProjectTemplateKind.allCases) { template in
                        Button {
                            appState.selectedTemplate = template
                            appState.selectedSection = .projects
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(tint(template).opacity(0.18))
                                            .frame(width: 48, height: 48)
                                        Image(systemName: icon(template))
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(tint(template))
                                    }
                                    Spacer()
                                    if appState.selectedTemplate == template {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.codeLabGreen)
                                    }
                                }
                                Text(template.rawValue)
                                    .font(.headline).foregroundStyle(.white)
                                Text(template.detail)
                                    .font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("Use Template →")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.codeLabPurple)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, minHeight: 175, alignment: .topLeading)
                            .codeLabCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.codeLabBackground)
    }

    private func icon(_ template: ProjectTemplateKind) -> String {
        switch template {
        case .empty: "folder"
        case .php: "chevron.left.forwardslash.chevron.right"
        case .organic: "leaf.fill"
        case .movesOS: "shippingbox.fill"
        case .api: "curlybraces.square.fill"
        }
    }

    private func tint(_ template: ProjectTemplateKind) -> Color {
        switch template {
        case .empty: Color.codeLabBlue
        case .php: Color.codeLabPurple
        case .organic: .green
        case .movesOS: .purple
        case .api: .blue
        }
    }
}
