import SwiftUI

struct RefGlassGroup<Content: View>: View {
    var spacing: CGFloat = Spacing.refS
    let content: Content

    init(spacing: CGFloat = Spacing.refS, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func refGlassCard(cornerRadius: CGFloat = 12) -> some View {
        if #available(iOS 26, *) {
            glassEffect(
                Glass.regular.tint(Color.refSurfaceElevated.opacity(0.55)),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            background(Color.refSurfaceElevated, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder
    func refGlassCapsule(tint: Color, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(
                Glass.regular.tint(tint.opacity(0.18)).interactive(interactive),
                in: Capsule()
            )
        } else {
            background(tint.opacity(0.18), in: Capsule())
        }
    }

    @ViewBuilder
    func refGlassCircle(tint: Color = .black.opacity(0.42), interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(
                Glass.regular.tint(tint).interactive(interactive),
                in: Circle()
            )
        } else {
            background(tint, in: Circle())
        }
    }

    @ViewBuilder
    func refGlassOverlay(
        cornerRadius: CGFloat = 8,
        tint: Color = .black.opacity(0.56),
        interactive: Bool = false
    ) -> some View {
        if #available(iOS 26, *) {
            glassEffect(
                Glass.regular.tint(tint).interactive(interactive),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            background(tint, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder
    func refPrimaryActionButtonStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func refSecondaryActionButtonStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}
