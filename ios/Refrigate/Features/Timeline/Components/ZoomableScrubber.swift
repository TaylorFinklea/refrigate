import SwiftUI

/// The bottom footage scrubber with a zoomable/pannable VIEW WINDOW. Instead of
/// crushing the whole day into the strip (so events are invisible), it shows a
/// configurable window (default from Settings, e.g. 2h) you can:
///   • pinch to zoom in/out (around the window centre),
///   • drag to pan across the day,
///   • tap to seek (opens the recorded player at that wall-clock time),
///   • jump via preset chips (1h / 2h / 6h / Day) and a "Now" button.
/// Renders from PRE-MERGED `FootageSegment`s, so re-rendering each frame is cheap.
struct ZoomableScrubber: View {
    let spans: [FootageSegment]
    let events: [TimelineEvent]
    /// The full day window the footage covers; the scrubber pans within it.
    let dayRange: ClosedRange<Date>
    /// Default window span (seconds) from Settings.
    let defaultSpan: TimeInterval
    /// Tap-to-seek → open the recorded player at this wall-clock time.
    var onSeek: (Date) -> Void = { _ in }
    /// When set (recorded playback), the playhead tracks this wall-clock time
    /// instead of "now". `nil` keeps the live NOW behavior.
    var playheadDate: Date? = nil

    @State private var viewStart: Date
    @State private var viewEnd: Date
    @State private var panAnchor: (start: Date, end: Date)?
    @State private var zoomAnchor: (span: TimeInterval, center: Date)?
    @State private var gestureDidZoom = false

    private let minSpan: TimeInterval = 5 * 60

    init(spans: [FootageSegment], events: [TimelineEvent], dayRange: ClosedRange<Date>,
         defaultSpan: TimeInterval, onSeek: @escaping (Date) -> Void = { _ in },
         playheadDate: Date? = nil) {
        self.spans = spans
        self.events = events
        self.dayRange = dayRange
        self.defaultSpan = defaultSpan
        self.onSeek = onSeek
        self.playheadDate = playheadDate
        let end = dayRange.upperBound
        let start = max(dayRange.lowerBound, end.addingTimeInterval(-defaultSpan))
        _viewStart = State(initialValue: start)
        _viewEnd = State(initialValue: end)
    }

    private var maxSpan: TimeInterval { dayRange.upperBound.timeIntervalSince(dayRange.lowerBound) }
    private var span: TimeInterval { viewEnd.timeIntervalSince(viewStart) }

    private var model: TimeScrubberModel {
        var m = FootageScrubberBuilder.windowed(spans: spans, events: events,
                                                viewStart: viewStart, viewEnd: viewEnd,
                                                now: dayRange.upperBound)
        // In recorded mode the playhead follows playback, not "now". Show it only
        // when it falls inside the current view window; otherwise hide it (the
        // user scrolled the window off the playback position).
        if let playheadDate {
            let total = viewEnd.timeIntervalSince(viewStart)
            let inWindow = total > 0 && playheadDate >= viewStart && playheadDate <= viewEnd
            m.playheadFraction = inWindow ? (playheadDate.timeIntervalSince(viewStart) / total) : 0
            m.playheadIsLive = false
        }
        return m
    }

    var body: some View {
        VStack(spacing: 8) {
            controls
            GeometryReader { geo in
                TimeScrubber(model: model, height: 40, knobSize: 24)
                    .contentShape(Rectangle())
                    .gesture(panGesture(width: geo.size.width).simultaneously(with: zoomGesture))
            }
            .frame(height: 56)
        }
        // A new day shifts the day window forward; if our view fell outside it,
        // snap back to the default. Footage-end advancing each poll does NOT
        // trigger this (the view stays inside), so the user's zoom is preserved.
        .onChange(of: dayRange) { _, new in
            if viewStart < new.lowerBound || viewEnd > new.upperBound { jumpToNow() }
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
            Text(windowLabel)
                .font(.signalMono(9))
                .foregroundStyle(Color.signalMutedDim)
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

    private var windowLabel: String {
        let style = Date.FormatStyle.dateTime.hour().minute()
        return "\(viewStart.formatted(style))–\(viewEnd.formatted(style))"
    }

    // MARK: - Window math

    /// Clamps a desired window into the day range, preserving its span where it
    /// fits; a span ≥ the whole day snaps to the full range.
    private func setWindow(start: Date, end: Date) {
        let desired = end.timeIntervalSince(start)
        if desired >= maxSpan {
            viewStart = dayRange.lowerBound
            viewEnd = dayRange.upperBound
            return
        }
        var s = start, e = end
        if s < dayRange.lowerBound { s = dayRange.lowerBound; e = s.addingTimeInterval(desired) }
        if e > dayRange.upperBound { e = dayRange.upperBound; s = e.addingTimeInterval(-desired) }
        viewStart = max(dayRange.lowerBound, s)
        viewEnd = min(dayRange.upperBound, e)
    }

    private func applySpan(_ newSpan: TimeInterval) {
        let clamped = min(max(newSpan, minSpan), maxSpan)
        let center = viewStart.addingTimeInterval(span / 2)
        setWindow(start: center.addingTimeInterval(-clamped / 2),
                  end: center.addingTimeInterval(clamped / 2))
    }

    private func jumpToNow() {
        let clamped = min(max(defaultSpan, minSpan), maxSpan)
        setWindow(start: dayRange.upperBound.addingTimeInterval(-clamped),
                  end: dayRange.upperBound)
    }

    // MARK: - Gestures

    private func panGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if panAnchor == nil { panAnchor = (viewStart, viewEnd) }
                guard let anchor = panAnchor, width > 0 else { return }
                let anchorSpan = anchor.end.timeIntervalSince(anchor.start)
                // Drag right → reveal earlier footage → shift the window earlier.
                let dt = -(Double(value.translation.width) / Double(width)) * anchorSpan
                setWindow(start: anchor.start.addingTimeInterval(dt),
                          end: anchor.end.addingTimeInterval(dt))
            }
            .onEnded { value in
                defer { panAnchor = nil; gestureDidZoom = false }
                // A near-stationary release that wasn't a pinch is a tap → seek.
                guard !gestureDidZoom, hypot(value.translation.width, value.translation.height) < 8, width > 0 else { return }
                let frac = min(max(Double(value.location.x) / Double(width), 0), 1)
                onSeek(viewStart.addingTimeInterval(frac * span))
            }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                gestureDidZoom = true
                if zoomAnchor == nil {
                    zoomAnchor = (span, viewStart.addingTimeInterval(span / 2))
                }
                guard let anchor = zoomAnchor else { return }
                let newSpan = min(max(anchor.span / value.magnification, minSpan), maxSpan)
                setWindow(start: anchor.center.addingTimeInterval(-newSpan / 2),
                          end: anchor.center.addingTimeInterval(newSpan / 2))
            }
            // Clear the zoom latch on end too — a pure pinch (no drag) otherwise
            // leaves `gestureDidZoom` set and eats the next tap-to-seek. The pan's
            // own <8px-translation check backstops the simultaneous-end case.
            .onEnded { _ in zoomAnchor = nil; gestureDidZoom = false }
    }
}
