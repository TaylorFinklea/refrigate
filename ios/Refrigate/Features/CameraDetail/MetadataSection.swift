import SwiftUI

struct MetadataSection: View {
    let camera: Camera

    var body: some View {
        RefCard {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                Text("Status").font(.refHeadline)
                RefMetricRow(label: "Enabled", value: camera.enabled ? "Yes" : "No")
                RefMetricRow(label: "Audio", value: camera.hasAudio ? "Yes" : "No")
                RefMetricRow(label: "Raw name", value: camera.name)
                if !camera.trackedObjects.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.refS) {
                        Text("Tracked objects").font(.refBody).foregroundStyle(Color.refForegroundMuted)
                        RefGlassGroup(spacing: Spacing.refS) {
                            FlowLayout(spacing: Spacing.refS) {
                                ForEach(camera.trackedObjects, id: \.self) { object in
                                    RefChip(text: object)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var lineWidth: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if lineWidth + size.width > width {
                totalHeight += lineHeight + spacing
                maxWidth = max(maxWidth, lineWidth - spacing)
                lineWidth = 0
                lineHeight = 0
            }
            lineWidth += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        totalHeight += lineHeight
        maxWidth = max(maxWidth, lineWidth - spacing)
        return CGSize(width: maxWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
