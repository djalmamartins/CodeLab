import SwiftUI

extension Color {
    static let codeLabBackground = Color(red: 0.035, green: 0.055, blue: 0.095)
    static let codeLabSidebar = Color(red: 0.045, green: 0.070, blue: 0.115)
    static let codeLabPanel = Color(red: 0.055, green: 0.085, blue: 0.135)
    static let codeLabPanelRaised = Color(red: 0.070, green: 0.105, blue: 0.165)
    static let codeLabPurple = Color(red: 0.43, green: 0.20, blue: 0.98)
    static let codeLabBlue = Color(red: 0.05, green: 0.55, blue: 1.0)
    static let codeLabGreen = Color(red: 0.16, green: 0.86, blue: 0.38)
    static let codeLabOrange = Color(red: 1.0, green: 0.42, blue: 0.08)
}

struct CodeLabCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.codeLabPanel.opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
            )
    }
}

extension View {
    func codeLabCard() -> some View { modifier(CodeLabCardModifier()) }
}

struct CodeLabGradientButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .foregroundStyle(.white)
            .background(
                LinearGradient(colors: [.codeLabPurple, .codeLabBlue], startPoint: .leading, endPoint: .trailing)
                    .opacity(configuration.isPressed ? 0.72 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
