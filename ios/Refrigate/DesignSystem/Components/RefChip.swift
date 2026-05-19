import SwiftUI

struct RefChip: View {
    let text: String
    var tint: Color = .refAccent

    var body: some View {
        Text(text)
            .font(.refCaption)
            .padding(.horizontal, Spacing.refS)
            .padding(.vertical, Spacing.refXS)
            .background(tint.opacity(0.18), in: Capsule())
            .foregroundStyle(tint)
    }
}
