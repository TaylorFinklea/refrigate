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
            .background(Color.refSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
