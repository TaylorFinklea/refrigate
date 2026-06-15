import SwiftUI

// Dense event rows for the Unified Timeline list. The iPhone variant
// (`SignalEventRow`) is the compact list row; the wide variant
// (`SignalEventRowWide`) is the iPad/macOS row with a larger thumb + duration
// badge. `GapRow` / `GapRowWide` render the dashed "no footage" separators.
// All sizes are pixel-specified to match the design mockups.

// MARK: - iPhone event row

/// Dense iPhone list row: 52×36 thumb with a 2px label-color left edge, a
/// two-line label/sub-label stack, and a trailing chevron.
struct SignalEventRow: View {
    let event: TimelineEvent
    /// Real snapshot URL + service; nil → the dark-gradient stand-in.
    var snapshotURL: URL? = nil
    var thumbnails: ThumbnailService? = nil

    var body: some View {
        HStack(spacing: 9) {
            SignalSnapshot(url: snapshotURL, thumbnails: thumbnails)
                .frame(width: 52, height: 36)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(event.color)
                        .frame(width: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 5))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(event.color)
                        .frame(width: 6, height: 6)
                    Text(event.oneLine)
                        .font(.signal(12, .semibold))
                        .foregroundStyle(.signalFg)
                        .lineLimit(1)
                }
                Text(event.subLine)
                    .font(.signal(10))
                    .foregroundStyle(.signalMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.signalMutedDim)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}

// MARK: - iPad / macOS event row

/// Wide event row: 64×44 thumb with a 3px label-color left edge and a
/// bottom-trailing duration badge, larger type, and no chevron.
struct SignalEventRowWide: View {
    let event: TimelineEvent
    var snapshotURL: URL? = nil
    var thumbnails: ThumbnailService? = nil

    var body: some View {
        HStack(spacing: 9) {
            SignalSnapshot(url: snapshotURL, thumbnails: thumbnails)
                .frame(width: 64, height: 44)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(event.color)
                        .frame(width: 3)
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .bottomTrailing) {
                    Text(event.durationText)
                        .font(.signalMono(8, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                        .padding(3)
                }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(event.color)
                        .frame(width: 6, height: 6)
                    Text(event.oneLine)
                        .font(.signal(13, .semibold))
                        .foregroundStyle(.signalFg)
                        .lineLimit(1)
                }
                Text(event.subLine)
                    .font(.signal(11))
                    .foregroundStyle(.signalMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Gap rows

/// A dashed horizontal line used as the "no footage" leading rule.
private struct DashedRule: View {
    var width: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            path.move(to: CGPoint(x: 0, y: midY))
            path.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(path,
                           with: .color(.signalMutedDim),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .frame(width: width, height: 1)
    }
}

/// iPhone "no footage" separator row: a 52-wide dashed rule + range caption.
struct GapRow: View {
    let gap: FootageGap

    var body: some View {
        HStack(spacing: 7) {
            DashedRule(width: 52)
            Text("No footage · \(gap.rangeText)")
                .font(.signal(10, .medium))
                .foregroundStyle(.signalMutedDim)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

/// iPad / macOS "no footage" separator row: a 64-wide dashed rule + caption.
struct GapRowWide: View {
    let gap: FootageGap

    var body: some View {
        HStack(spacing: 7) {
            DashedRule(width: 64)
            Text("No footage · \(gap.rangeText)")
                .font(.signal(10, .medium))
                .foregroundStyle(.signalMutedDim)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

// MARK: - Previews

private struct SignalEventRowPreviewList: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(MockTimelineData.entries.enumerated()), id: \.element.id) { index, entry in
                if index != 0 {
                    Color.signalHairline.frame(height: 1)
                }
                switch entry {
                case .event(let event):
                    SignalEventRow(event: event)
                case .gap(let gap):
                    GapRow(gap: gap)
                }
            }
        }
    }
}

private struct SignalEventRowWidePreviewList: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(MockTimelineData.entries.enumerated()), id: \.element.id) { index, entry in
                if index != 0 {
                    Color.signalHairline.frame(height: 1)
                }
                switch entry {
                case .event(let event):
                    SignalEventRowWide(event: event)
                case .gap(let gap):
                    GapRowWide(gap: gap)
                }
            }
        }
    }
}

#Preview("Compact · Dark") {
    SignalEventRowPreviewList()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.signalBg)
        .preferredColorScheme(.dark)
}

#Preview("Compact · Light") {
    SignalEventRowPreviewList()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.signalBg)
        .preferredColorScheme(.light)
}

#Preview("Wide · Dark") {
    SignalEventRowWidePreviewList()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.signalBg)
        .preferredColorScheme(.dark)
}

#Preview("Wide · Light") {
    SignalEventRowWidePreviewList()
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.signalBg)
        .preferredColorScheme(.light)
}
