import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

private enum CodeLabBrandAsset: String {
    case mark = "codelab-mark"
    case logo = "codelab-logo"
    case mono = "codelab-logo-mono"
}

private struct CodeLabSVGAsset: View {
    let asset: CodeLabBrandAsset
    let width: CGFloat?
    let height: CGFloat?

    var body: some View {
        Group {
            #if canImport(AppKit)
            if let url = Bundle.module.url(forResource: asset.rawValue, withExtension: "svg"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .frame(width: width, height: height)
    }

    private var fallback: some View {
        Image(systemName: "chevron.left.forwardslash.chevron.right")
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.codeLabPurple)
            .padding(6)
    }
}

struct CodeLabMark: View {
    var size: CGFloat = 42
    var showsTerminal = true

    var body: some View {
        CodeLabSVGAsset(asset: .mark, width: size, height: size)
            .shadow(color: Color.codeLabPurple.opacity(0.20), radius: size * 0.14, y: size * 0.04)
            .accessibilityLabel("CodeLab")
    }
}

struct CodeLabWordmark: View {
    var compact = false

    var body: some View {
        if compact {
            CodeLabSVGAsset(asset: .logo, width: 142, height: 42)
                .accessibilityLabel("CodeLab")
        } else {
            CodeLabSVGAsset(asset: .logo, width: 190, height: 58)
                .accessibilityLabel("CodeLab Local Development Environment")
        }
    }
}
