import SwiftUI

// The signature filmstrip scrubber for the Unified Timeline redesign. Renders a
// TimeScrubberModel as an hour-ruler row + a weighted filmstrip with event ticks
// and a draggable playhead, positioned by fraction via GeometryReader. A
// degraded (events-only) variant covers the no-recordings state.

// MARK: - Time scrubber

/// The full filmstrip scrubber: hour labels above a weighted footage strip with
/// fractional event ticks and a fraction-positioned playhead.
struct TimeScrubber: View {
    var model: TimeScrubberModel
    var height: CGFloat = 40
    var knobSize: CGFloat = 24
    /// Tap/drag-to-seek along the strip. Receives the 0…1 fraction of the
    /// x-position and whether this is the final value (drag end / tap release).
    /// Fires continuously during a drag so callers can scrub live; nil makes the
    /// strip purely decorative (previews, no recordings). This is the strip's ONE
    /// gesture — callers must not wrap it with their own `.gesture`, which would
    /// shadow this one (the inner gesture wins).
    var onSeek: ((Double, Bool) -> Void)? = nil

    /// Inter-cell gap in the filmstrip HStack; subtracted from each cell's width.
    private let cellGap: CGFloat = 2
    private let cellBase = Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x18 / 255)

    private var totalWeight: Double {
        let sum = model.cells.reduce(0) { $0 + $1.weight }
        return sum > 0 ? sum : 1
    }

    var body: some View {
        VStack(spacing: 8) {
            hourRow
            strip
        }
    }

    // MARK: Hour-label row

    private var hourRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.hourLabels.enumerated()), id: \.offset) { index, label in
                Text(label)
                    .font(.signalMono(9))
                    .foregroundStyle(Color.signalMutedDim)
                if index < model.hourLabels.count - 1 {
                    Spacer(minLength: 0)
                        .frame(maxWidth: .infinity)
                }
            }
            if let nowLabel = model.nowLabel {
                Spacer(minLength: 0)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 4) {
                    GlowDot(color: .signalLive, size: 6)
                    Text(nowLabel)
                        .font(.signalMono(9, .bold))
                        .foregroundStyle(Color.signalLive)
                }
            }
        }
    }

    // MARK: Filmstrip + ticks + playhead

    private var strip: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                filmstrip(width: geo.size.width)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                ForEach(model.ticks) { tick in
                    Rectangle()
                        .fill(tick.color)
                        .frame(width: 3, height: height + 6)
                        .cornerRadius(2)
                        .offset(x: geo.size.width * tick.fraction - 1.5, y: -3)
                }

                if model.playheadFraction > 0 {
                    playhead(width: geo.size.width)
                }
            }
            // Tap or drag the strip to seek. onChanged fires continuously, onEnded
            // marks the final value. The gesture is attached ONLY when onSeek is
            // set — so a wrapper (the zoomable scrubber) can add pan/pinch without
            // this one shadowing it (an inner gesture wins over an outer one).
            .contentShape(Rectangle())
            .modifier(SeekGesture(width: geo.size.width, onSeek: onSeek))
        }
        .frame(height: height)
    }

    private func filmstrip(width: CGFloat) -> some View {
        let count = model.cells.count
        // Total horizontal space consumed by inter-cell gaps.
        let gapTotal = cellGap * CGFloat(max(count - 1, 0))
        return HStack(spacing: cellGap) {
            ForEach(Array(model.cells.enumerated()), id: \.element.id) { index, cell in
                let frac = CGFloat(cell.weight / totalWeight)
                let cellWidth = max(width * frac - (gapTotal * frac), 0)
                Group {
                    if cell.isGap {
                        HatchFill(stripe: Color.signalRecording.opacity(0.45), base: cellBase)
                    } else {
                        Rectangle()
                            .fill(index.isMultiple(of: 2) ? LinearGradient.signalFilmA
                                                          : LinearGradient.signalFilmB)
                    }
                }
                .frame(width: cellWidth)
            }
        }
    }

    private func playhead(width: CGFloat) -> some View {
        let x = width * model.playheadFraction
        // A clean vertical line with a small triangle cap — no big circular knob.
        // The whole strip is draggable, so the playhead is a position indicator,
        // not a grab handle.
        return Rectangle()
            .fill(.white)
            .frame(width: 2.5, height: height + 16)
            .overlay(alignment: .top) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white)
                    .offset(y: -8)
            }
            .shadow(color: .black.opacity(0.55), radius: 2.5)
            .offset(x: x - 1.25, y: -8)
    }
}

/// Attaches the tap/drag-to-seek gesture only when `onSeek` is non-nil, so a
/// decorative or wrapped TimeScrubber doesn't shadow an outer gesture.
private struct SeekGesture: ViewModifier {
    let width: CGFloat
    let onSeek: ((Double, Bool) -> Void)?

    func body(content: Content) -> some View {
        if let onSeek {
            content.gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in emit(v.location.x, onSeek, false) }
                    .onEnded { v in emit(v.location.x, onSeek, true) }
            )
        } else {
            content
        }
    }

    private func emit(_ x: CGFloat, _ onSeek: (Double, Bool) -> Void, _ isFinal: Bool) {
        guard width > 0 else { return }
        onSeek(min(max(x / width, 0), 1), isFinal)
    }
}

// MARK: - Degraded track

/// The events-only scrubber state: a dashed empty track shown when continuous
/// recording is unavailable. Either an informational message or faint class-color
/// ticks hint at the missing footage layer.
struct DegradedScrubberTrack: View {
    var message: String? = nil
    /// Real event-positioned ticks (from `TimelineViewModel.degradedScrubber`).
    /// Empty → a static placeholder hint (previews / no data).
    var ticks: [TimeScrubberModel.Tick] = []

    private let trackHeight: CGFloat = 34
    private let trackFill = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x1b / 255)

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(trackFill)
            .frame(height: trackHeight)
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.1),
                            style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
            }
            .overlay {
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 1)
            }
            .overlay {
                if let message {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.signalMutedDim)
                        Text(message)
                            .font(.signal(10, .semibold))
                            .foregroundStyle(Color.signalMuted)
                    }
                } else {
                    faintTicks
                }
            }
    }

    private var faintTicks: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                ForEach(resolvedTicks) { tickModel in
                    tick(at: CGFloat(tickModel.fraction), color: tickModel.color, width: geo.size.width)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    /// Real ticks when supplied, otherwise a static four-tick placeholder.
    private var resolvedTicks: [TimeScrubberModel.Tick] {
        ticks.isEmpty ? Self.placeholderTicks : ticks
    }

    private static let placeholderTicks: [TimeScrubberModel.Tick] = [
        .init(id: 0, fraction: 0.30, detectionClass: .person),
        .init(id: 1, fraction: 0.55, detectionClass: .vehicle),
        .init(id: 2, fraction: 0.62, detectionClass: .animal),
        .init(id: 3, fraction: 0.78, detectionClass: .person),
    ]

    private func tick(at fraction: CGFloat, color: Color, width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: 2, height: 16)
            .opacity(0.5)
            .offset(x: width * fraction - 1)
    }
}

// MARK: - Preview

#Preview {
    @MainActor func column() -> some View {
        VStack(spacing: Spacing.refXL) {
            TimeScrubber(model: MockTimelineData.timelineScrubber)
            TimeScrubber(model: MockTimelineData.playerScrubber, height: 38, knobSize: 22)
            TimeScrubber(model: MockTimelineData.viewerScrubber, height: 46, knobSize: 26)
            DegradedScrubberTrack()
            DegradedScrubberTrack(message: "Continuous recording unavailable — jump between events")
        }
        .padding(Spacing.refL)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.signalBg)
    }

    return VStack(spacing: 0) {
        column().preferredColorScheme(.dark)
        column().preferredColorScheme(.light)
    }
}
