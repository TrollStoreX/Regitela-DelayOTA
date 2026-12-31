import SwiftUI

/// Liquid Glass on iOS 26+, frosted material fallback on older systems.
struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 24

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(.secondarySystemBackground).opacity(0.72))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
                )
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }

    /// Native Liquid Glass button style where available.
    @ViewBuilder
    func glassButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(BorderlessButtonStyle())
        }
    }
}

/// Soft backdrop so the glass surfaces have something to refract.
struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
            Circle()
                .fill(Color.blue.opacity(0.28))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -130, y: -260)
            Circle()
                .fill(Color(red: 0.19, green: 0.69, blue: 0.78).opacity(0.24))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 150, y: -60)
            Circle()
                .fill(Color(red: 0.35, green: 0.34, blue: 0.84).opacity(0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 100)
                .offset(x: -90, y: 300)
        }
        .ignoresSafeArea()
    }
}
