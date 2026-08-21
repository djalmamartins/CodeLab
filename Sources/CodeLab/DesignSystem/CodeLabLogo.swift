import SwiftUI

struct CodeLabMark: View {
    var size: CGFloat = 42
    var showsTerminal = true

    var body: some View {
        ZStack {
            AngularGradient(
                colors: [.codeLabPurple, Color.purple, .codeLabBlue, .codeLabPurple],
                center: .center
            )
            .mask(
                CodeLabCShape()
                    .fill(style: FillStyle(eoFill: true))
            )

            if showsTerminal {
                HStack(spacing: size * 0.035) {
                    Text(">")
                    RoundedRectangle(cornerRadius: 2)
                        .frame(width: size * 0.18, height: max(2, size * 0.055))
                }
                .font(.system(size: size * 0.29, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .offset(x: size * 0.015)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.codeLabPurple.opacity(0.22), radius: size * 0.18, y: size * 0.05)
        .accessibilityLabel("CodeLab")
    }
}

private struct CodeLabCShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var outer = Path()
        let points: [CGPoint] = [
            CGPoint(x: 0.50*w, y: 0.02*h), CGPoint(x: 0.88*w, y: 0.22*h),
            CGPoint(x: 0.88*w, y: 0.40*h), CGPoint(x: 0.68*w, y: 0.49*h),
            CGPoint(x: 0.68*w, y: 0.34*h), CGPoint(x: 0.50*w, y: 0.25*h),
            CGPoint(x: 0.28*w, y: 0.37*h), CGPoint(x: 0.28*w, y: 0.64*h),
            CGPoint(x: 0.50*w, y: 0.76*h), CGPoint(x: 0.69*w, y: 0.66*h),
            CGPoint(x: 0.69*w, y: 0.82*h), CGPoint(x: 0.50*w, y: 0.98*h),
            CGPoint(x: 0.10*w, y: 0.77*h), CGPoint(x: 0.10*w, y: 0.23*h)
        ]
        outer.move(to: points[0])
        points.dropFirst().forEach { outer.addLine(to: $0) }
        outer.closeSubpath()
        return outer
    }
}

struct CodeLabWordmark: View {
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            CodeLabMark(size: compact ? 30 : 42)
            VStack(alignment: .leading, spacing: compact ? 0 : 1) {
                HStack(spacing: 0) {
                    Text("Code").foregroundStyle(.white)
                    Text("Lab")
                        .foregroundStyle(LinearGradient(colors: [.codeLabPurple, .codeLabBlue], startPoint: .leading, endPoint: .trailing))
                }
                .font(.system(size: compact ? 20 : 26, weight: .bold, design: .rounded))
                if !compact {
                    Text("LOCAL DEVELOPMENT")
                        .font(.system(size: 9, weight: .medium))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
