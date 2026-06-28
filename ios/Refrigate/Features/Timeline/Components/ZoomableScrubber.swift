import SwiftUI

/// Apple-Home-style footage scrubber: a FIXED center playhead with the footage
/// strip, event ticks, and time ruler sliding UNDER it. Drag the strip to scrub
/// — the time under the center playhead is the playback position you're
/// selecting; it commits (plays from there) on release. Pinch zooms the visible
/// span around the playhead; the preset chips + Now snap to the live edge at a
/// preset zoom (so changing the period always jumps you to the recent footage).
/// Renders from PRE-MERGED `FootageSegment`s, so re-rendering each frame is cheap.
struct ZoomableScrubber: View {
    let spans: [FootageSegment]
    let events: [TimelineEvent]
    /// The full range the scrubber can cover (dayStart…now).
    let dayRange: ClosedRange<Date>
    /// Default visible span (seconds) from Settings.
    let defaultSpan: TimeInterval
    /// Fired as the user drags the strip — the wall-clock time now under the
    /// center playhead — and once more on release (`isFinal == true`). Callers
    /// commit playback on the final value; the intermediate values are for live
    /// feedback (a preview/seek) if the caller wants it.
    var onScrub: (Date, _ span: TimeInterval, _ isFinal: Bool) -> Void = { _, _, _ in }
    /// Now/preset chips → jump to the live edge (return to live).
    var onLive: () -> Void = {}
    /// Current playback position (recorded). `nil` → live; the playhead centers
    /// on `now`. While the user drags, this is ignored (the drag wins).
    var playheadDate: Date? = nil

    /// Seconds under the playhead = the selected/playing time. The window is
    /// symmetric around it, so the playhead is always dead-center.
    @State private var center: Date = .distantPast
    @State private var span: TimeInterval = 0
    @State private var dragAnchorCenter: Date?
    @State private var zoomAnchorSpan: TimeInterval?
    @State private var isDragging = false
    @State private var didInit = false

    private let minSpan: TimeInterval = 5 * 60

    private var maxSpan: TimeInterval {
        max(minSpan, dayRange.upperBound.timeIntervalSince(dayRange.lowerBound))
    }
    private var viewStart: Date { center.addingTimeInterval(-span / 2) }
    private var viewEnd: Date { center.addingTimeInterval(span / 2) }
    private var atLiveEdge: Bool { abs(center.timeIntervalSince(dayRange.upperBound)) < 2 }

    private func clampCenter(_ date: Date) -> Date {
        min(max(date, dayRange.lowerBound), dayRange.upperBound)
    }

    private var model: TimeScrubberModel {
        var m = FootageScrubberBuilder.windowed(spans: spans, events: events,
                                                viewStart: viewStart, viewEnd: viewEnd,
                                                now: dayRange.upperBound)
        // The playhead is the scrub position, pinned dead-center by construction.
        m.playheadFraction = 0.5
        m.playheadIsLive = atLiveEdge
        return m
    }

    var body: some View {
        VStack(spacing: 8) {
            controls
            GeometryReader { geo in
                TimeScrubber(model: model, height: 40, knobSize: 24)
                    .contentShape(Rectangle())
                    .gesture(dragGesture(width: geo.size.width).simultaneously(with: zoomGesture))
            }
            .frame(height: 56)
        }
        .onAppear {
            guard !didInit else { return }
            span = min(max(defaultSpan, minSpan), maxSpan)
            center = clampCenter(playheadDate ?? dayRange.upperBound)
            didInit = true
        }
        // Only the user's drag (or returning to live) moves the playhead — NOT the
        // player's reported position. A recorded player that's loading or failed
        // reports fraction 0 (= midnight on a day-long VOD); letting that drive the
        // center yanked the scrubber back to midnight after every seek. So we sync
        // FROM the player only when it goes live (nil → snap to the live edge).
        .onChange(of: playheadDate) { _, new in
            guard !isDragging, new == nil else { return }
            center = clampCenter(dayRange.upperBound)
        }
        // As the day advances (footage end moves), keep the window valid. If we
        // were sitting at the live edge, ride it forward.
        .onChange(of: dayRange) { old, new in
            span = min(span, max(minSpan, new.upperBound.timeIntervalSince(new.lowerBound)))
            // If we were riding the live edge, follow it forward as the day
            // advances; otherwise just keep the playhead inside the new range.
            let wasLive = abs(center.timeIntervalSince(old.upperBound)) < 2
            center = wasLive ? new.upperBound : clampCenter(center)
        }
    }

    // MARK: - Controls

    private var presets: [(label: String, span: TimeInterval)] {
        [("1h", 3600), ("2h", 7200), ("6h", 21600), ("Day", maxSpan)]
    }

    private var controls: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.label) { preset in
                chip(preset.label, active: abs(span - preset.span) < 60) { applySpan(preset.span) }
            }
            Spacer(minLength: 6)
            Text(centerLabel)
                .font(.signalMono(9))
                .foregroundStyle(atLiveEdge ? Color.signalLive : Color.signalMutedDim)
                .lineLimit(1)
            Button(action: jumpToNow) {
                HStack(spacing: 4) {
                    GlowDot(color: .signalLive, size: 5)
                    Text("Now").font(.signal(10, .semibold)).foregroundStyle(Color.signalLive)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.signalLive.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func chip(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.signal(10, .semibold))
                .foregroundStyle(active ? Color.black.opacity(0.9) : Color.signalFg.opacity(0.85))
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(active ? Color.signalAccent : Color.signalCard, in: Capsule())
                .overlay(active ? nil : Capsule().strokeBorder(Color.signalHairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// The time under the playhead — what you're selecting — or LIVE at the edge.
    private var centerLabel: String {
        atLiveEdge ? "LIVE" : center.formatted(.dateTime.hour().minute())
    }

    // MARK: - Window math

    private func applySpan(_ newSpan: TimeInterval) {
        // Period chips are now-anchored: set the zoom AND jump to the live edge.
        span = min(max(newSpan, minSpan), maxSpan)
        center = dayRange.upperBound
        onLive()
    }

    private func jumpToNow() {
        center = dayRange.upperBound
        onLive()
    }

    // MARK: - Gestures

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                if dragAnchorCenter == nil { dragAnchorCenter = center; isDragging = true }
                guard let anchor = dragAnchorCenter, width > 0 else { return }
                // Drag right → reveal earlier footage → the playhead time moves earlier.
                let dt = -(Double(value.translation.width) / Double(width)) * span
                center = clampCenter(anchor.addingTimeInterval(dt))
                onScrub(center, span, false)
            }
            .onEnded { _ in
                defer { dragAnchorCenter = nil; isDragging = false }
                onScrub(center, span, true)
            }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomAnchorSpan == nil { zoomAnchorSpan = span }
                guard let anchor = zoomAnchorSpan else { return }
                span = min(max(anchor / value.magnification, minSpan), maxSpan)
            }
            .onEnded { _ in zoomAnchorSpan = nil }
    }
}
