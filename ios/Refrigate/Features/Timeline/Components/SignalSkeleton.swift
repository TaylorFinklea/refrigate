import SwiftUI

// Loading skeleton for the Unified Timeline list. Mirrors the dense
// `SignalEventRow` layout (52×36 thumb + two-line label stack) with neutral
// `signalCard` placeholder blocks and a subtle shimmer, so the list keeps its
// rhythm while real entries load in. Pure SwiftUI animation — no Timer — so it
// stays Sendable-clean.

/// A vertical stack of `count` placeholder rows, each mirroring `SignalEventRow`
/// and separated by a `signalHairline` divider.
struct SignalSkeletonRows: View {
    var count: Int = 8

    @State private var phase: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                if index != 0 {
                    Color.signalHairline.frame(height: 1)
                }
                row
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }

    private var row: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.signalCard)
                .frame(width: 52, height: 36)

            VStack(alignment: .leading, spacing: 6) {
                Capsule()
                    .fill(Color.signalCard)
                    .frame(width: 140, height: 10)
                Capsule()
                    .fill(Color.signalCard)
                    .frame(width: 90, height: 8)
            }

            Spacer()
        }
        .opacity(phase)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}

// MARK: - Preview

private struct SignalSkeletonPreview: View {
    var body: some View {
        SignalSkeletonRows()
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.signalBg)
    }
}

#Preview("Skeleton · Dark") {
    SignalSkeletonPreview()
        .preferredColorScheme(.dark)
}

#Preview("Skeleton · Light") {
    SignalSkeletonPreview()
        .preferredColorScheme(.light)
}
