import SwiftUI

/// The Unified Timeline home (iPhone). A live-glance strip, the dense event
/// list with no-footage gaps, and the signature filmstrip scrubber pinned to
/// the bottom above the tab bar. Degrades to events-only when the server has no
/// recordings (Phase 6).
struct SignalTimelineScreen: View {
    let entries: [TimelineEntry]
    let cameras: [CameraStatus]
    let scrubber: TimeScrubberModel
    let capabilities: ServerCapabilities
    var onSelect: (TimelineEvent) -> Void = { _ in }
    var onSeekTime: (Date) -> Void = { _ in }
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (TimelineEvent) -> URL? = { _ in nil }
    var cameraSnapshotURL: (CameraStatus) -> URL? = { _ in nil }
    // Footage for the zoomable scrubber (recordings path).
    var footageSpans: [FootageSegment] = []
    var footageEvents: [TimelineEvent] = []
    var footageWindow: ClosedRange<Date>? = nil

    @State private var filter = TimelineFilter()
    @State private var showingFilter = false
    @AppStorage("timelineDefaultWindowSeconds") private var defaultWindow: Double = 7200

    private var liveCameras: [CameraStatus] { cameras.filter(\.isLive) }
    private var filteredEntries: [TimelineEntry] { filter.apply(to: entries) }

    /// Cameras with an event in the last 15 min — surfaced first in the strip and
    /// flagged with an activity dot so the useful cameras are the visible ones.
    private var recentCameraNames: Set<String> {
        let cutoff = Date().addingTimeInterval(-15 * 60)
        var names: Set<String> = []
        for case .event(let event) in entries where event.start >= cutoff {
            names.insert(event.camera)
        }
        return names
    }

    /// Live cameras, recently-active ones first (stable within each group).
    private var stripCameras: [CameraStatus] {
        liveCameras.enumerated().sorted { lhs, rhs in
            let l = recentCameraNames.contains(lhs.element.displayName) ? 0 : 1
            let r = recentCameraNames.contains(rhs.element.displayName) ? 0 : 1
            return l != r ? l < r : lhs.offset < rhs.offset
        }.map(\.element)
    }

    private func toggleCameraFilter(_ name: String) {
        if filter.cameras.contains(name) { filter.cameras.remove(name) }
        else { filter.cameras.insert(name) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !capabilities.hasRecordings {
                RecordingsUnavailableBanner()
                    .padding(.horizontal, 16)
                    .padding(.top, 11)
            }
            liveStrip
            list
        }
        .background(Color.signalBg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { scrubberBar }
        .sheet(isPresented: $showingFilter) {
            TimelineFilterSheet(filter: $filter, cameras: cameras)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Timeline")
                    .font(.signal(21, .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.signalFg)
                Text("Today")
                    .font(.signal(11, .medium))
                    .foregroundStyle(Color.signalMuted)
            }
            Spacer()
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    GlowDot(color: .signalLive, size: 6)
                    Text("\(liveCameras.count) live")
                        .font(.signal(10, .semibold))
                        .foregroundStyle(Color.signalLive)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.signalLive.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

                Button { showingFilter = true } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(filter.isActive ? Color.signalAccent : Color.signalMuted)
                        .frame(width: 28, height: 28)
                        .background(filter.isActive ? Color.signalAccentBg : Color.signalCard,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .overlay(alignment: .topTrailing) {
                            if filter.isActive {
                                Text("\(filter.activeCount)")
                                    .font(.signalMono(8, .bold)).foregroundStyle(Color.black.opacity(0.9))
                                    .frame(width: 13, height: 13)
                                    .background(Color.signalAccent, in: Circle())
                                    .offset(x: 4, y: -4)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    // MARK: - Live-glance strip

    private var liveStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(stripCameras) { camera in
                    Button { toggleCameraFilter(camera.displayName) } label: {
                        LiveGlanceTile(name: camera.displayName,
                                       snapshotURL: cameraSnapshotURL(camera),
                                       thumbnails: thumbnails,
                                       isSelected: filter.cameras.contains(camera.displayName),
                                       isActive: recentCameraNames.contains(camera.displayName))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    // MARK: - List

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filteredEntries) { entry in
                    switch entry {
                    case .event(let event):
                        Button { onSelect(event) } label: {
                            SignalEventRow(event: event,
                                           snapshotURL: snapshotURL(event),
                                           thumbnails: thumbnails)
                        }
                        .buttonStyle(.plain)
                    case .gap(let gap):
                        GapRow(gap: gap)
                            .background(Color.white.opacity(0.015))
                    }
                    Rectangle().fill(Color.signalHairline).frame(height: 1)
                }
                if filteredEntries.isEmpty && filter.isActive {
                    Text("No events match this filter")
                        .font(.signal(13)).foregroundStyle(Color.signalMuted)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.signalHairline).frame(height: 1)
        }
    }

    // MARK: - Bottom scrubber

    private var scrubberBar: some View {
        VStack(spacing: 0) {
            Group {
                if capabilities.hasRecordings, let window = footageWindow {
                    ZoomableScrubber(spans: footageSpans, events: footageEvents,
                                     dayRange: window, defaultSpan: defaultWindow,
                                     onScrub: { date, _, isFinal in if isFinal { onSeekTime(date) } })
                } else {
                    VStack(spacing: 9) {
                        HStack {
                            Label("Scrub timeline unavailable", systemImage: "info.circle")
                                .font(.signal(10, .semibold))
                                .foregroundStyle(Color.signalMuted)
                            Spacer()
                            Text("events only")
                                .font(.signalMono(9))
                                .foregroundStyle(Color.signalMutedDim)
                        }
                        DegradedScrubberTrack(ticks: scrubber.ticks)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 13)
        }
        .background(.ultraThinMaterial)
        .background(Color.signalBg.opacity(0.6))
        .signalTopHairline()
    }
}

/// The amber "recordings unavailable" banner shown in degraded mode.
struct RecordingsUnavailableBanner: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "info.circle")
                .font(.system(size: 14))
                .foregroundStyle(Color.signalRecording)
            VStack(alignment: .leading, spacing: 3) {
                Text("Recordings unavailable")
                    .font(.signal(11, .semibold))
                    .foregroundStyle(Color.signalRecording)
                Text("Live & detections work · continuous footage coming soon")
                    .font(.signal(10))
                    .foregroundStyle(Color.signalMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.signalRecording.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.signalRecording.opacity(0.24), lineWidth: 1))
    }
}

#Preview("Timeline · full · dark") {
    SignalTimelineScreen(
        entries: MockTimelineData.entries,
        cameras: MockTimelineData.cameras,
        scrubber: MockTimelineData.timelineScrubber,
        capabilities: .full
    )
    .preferredColorScheme(.dark)
}

#Preview("Timeline · degraded · dark") {
    SignalTimelineScreen(
        entries: MockTimelineData.entries,
        cameras: MockTimelineData.cameras,
        scrubber: MockTimelineData.degradedScrubber,
        capabilities: .degraded
    )
    .preferredColorScheme(.dark)
}

#Preview("Timeline · full · light") {
    SignalTimelineScreen(
        entries: MockTimelineData.entries,
        cameras: MockTimelineData.cameras,
        scrubber: MockTimelineData.timelineScrubber,
        capabilities: .full
    )
    .preferredColorScheme(.light)
}
