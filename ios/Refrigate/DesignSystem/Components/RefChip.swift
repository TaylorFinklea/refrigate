import SwiftUI

struct RefChip: View {
    let text: String
    var tint: Color = .refAccent

    var body: some View {
        Text(text)
            .font(.refCaption)
            .foregroundStyle(tint)
            .padding(.horizontal, Spacing.refS)
            .padding(.vertical, Spacing.refXS)
            .refGlassCapsule(tint: tint)
    }
}
