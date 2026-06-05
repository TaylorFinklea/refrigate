import SwiftUI

struct RefCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(Spacing.refL)
            .frame(maxWidth: .infinity, alignment: .leading)
            .refGlassCard(cornerRadius: 12)
    }
}
