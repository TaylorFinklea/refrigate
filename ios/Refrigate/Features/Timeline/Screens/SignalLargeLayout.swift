import SwiftUI

/// The viewer-centric large-screen layout (iPad regular width / Mac): a big
/// viewer with the thick timeline + transport beneath it, and a dense events
/// list on the right. The app's sidebarAdaptable TabView already supplies the
/// left sidebar, so this is the detail content for the Timeline destination.
struct SignalLargeLayout: View {
    let entries: [TimelineEntry]
    let cameras: [CameraStatus]
    let scrubber: TimeScrubberModel
    let capabilities: ServerCapabilities
    var onSelect: (TimelineEvent) -> Void = { _ in }
    var onSeekTime: (Date) -> Void = { _ in }
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (TimelineEvent) -> URL? = { _ in nil }
    var cameraSnapshotURL: (CameraStatus) -> URL? = { _ in nil }
    var onOpenCamera: (CameraStatus) -> Void = { _ in }
    var footageSpans: [FootageSegment] = []
    var footageEvents: [TimelineEvent] = []
    var footageWindow: ClosedRange<Date>? = nil

    @State private var filter = TimelineFilter()
    @AppStorage("timelineDefaultWindowSeconds") private var defaultWindow: Double = 7200

    private var focusedCameraStatus: CameraStatus? { cameras.first(where: \.isLive) ?? cameras.first }
    private var focusedCamera: String { focusedCameraStatus?.displayName ?? "Camera" }
    private var chipEvents: [TimelineEvent] {
        entries.compactMap { if case .event(let e) = $0 { e } else { nil } }
    }

    var body: some View {
        HStack(spacing: 0) {
            centerColumn
                .overlay(alignment: .trailing) { Rectangle().fill(Color.signalHairline).frame(width: 1) }
            eventsColumn.frame(width: 320)
        }
        .background(Color.signalBg.ignoresSafeArea())
    }

    // MARK: - Center: viewer + timeline

    private var centerColumn: some View {
        VStack(spacing: 0) {
            viewer
            timelinePanel
        }
    }

    private var viewer: some View {
        ZStack {
            // A real auto-refreshing snapshot of the focused camera (the gradient
            // is the fallback while it loads / in the simulator). Replaces the old
            // static placeholder + hardcoded timestamp.
            if let focusedCameraStatus {
                SignalSnapshot(url: cameraSnapshotURL(focusedCameraStatus),
                               thumbnails: thumbnails, fallback: .signalTile, refreshInterval: 5)
            } else {
                RadialGradient.signalViewer
            }
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            HStack(spacing: 9) {
                Text(focusedCamera).font(.signal(18, .semibold)).foregroundStyle(.white)
                viewerPill
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Tap to open the focused camera's full live view (the proven
            // CameraDetailScreen) — a real action, not a decorative icon.
            Button {
                if let focusedCameraStatus { onOpenCamera(focusedCameraStatus) }
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 24)).foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var viewerPill: some View {
        HStack(spacing: 6) {
            GlowDot(color: .signalLive, size: 7)
            Text("LIVE").font(.signalMono(11)).foregroundStyle(.signalLive)
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.signalLive.opacity(0.35), lineWidth: 1))
    }

    private var timelinePanel: some View {
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                ForEach(chipEvents.prefix(3)) { event in
                    LabelChip(detectionClass: event.detectionClass,
                              text: "\(event.label.uppercased()) \(event.timeText)")
                }
                Spacer()
                transport
            }
            if capabilities.hasRecordings, let window = footageWindow {
                ZoomableScrubber(spans: footageSpans, events: footageEvents,
                                 dayRange: window, defaultSpan: defaultWindow,
                                 onScrub: { date, _, isFinal in if isFinal { onSeekTime(date) } })
            } else {
                DegradedScrubberTrack(message: "Continuous recording unavailable — jump between events")
            }
        }
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 18)
        .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x16 / 255))
        .signalTopHairline()
    }

    // A real action button (the old backward/pause/forward icons were decorative
    // — there was no player behind them). Opens the focused camera's live view;
    // recorded scrubbing is reached by tapping the filmstrip below.
    private var transport: some View {
        Button {
            if let focusedCameraStatus { onOpenCamera(focusedCameraStatus) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "play.rectangle.fill").font(.system(size: 14))
                Text("Open \(focusedCamera) live").font(.signal(11, .semibold)).lineLimit(1)
            }
            .foregroundStyle(.signalLive)
            .padding(.horizontal, 13).padding(.vertical, 9)
            .background(Color.signalLive.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        // Keep the button at its intrinsic width so the chips row never
        // compresses the label into a wrapped column.
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Right: events list

    private var eventsColumn: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Events").font(.signal(19, .bold)).tracking(-0.4).foregroundStyle(.signalFg)
                    Spacer()
                    Text("Today · \(filteredEventCount)").font(.signal(12, .medium)).foregroundStyle(.signalMuted)
                }
                HStack(spacing: 6) {
                    ForEach(Self.filterOptions, id: \.title) { option in
                        filterChip(option)
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 13)
            .signalBottomHairline()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredEntries) { entry in
                        switch entry {
                        case .event(let event):
                            Button { onSelect(event) } label: {
                                SignalEventRowWide(event: event,
                                                   snapshotURL: snapshotURL(event),
                                                   thumbnails: thumbnails)
                            }
                            .buttonStyle(.plain)
                        case .gap(let gap):
                            GapRowWide(gap: gap).background(Color.white.opacity(0.015))
                        }
                        Rectangle().fill(Color.signalHairline).frame(height: 1)
                    }
                }
            }
        }
    }

    private func filterChip(_ option: FilterOption) -> some View {
        let active = option.detectionClass == filter.detectionClass
        return Button { filter.detectionClass = option.detectionClass } label: {
            Text(option.title).font(.signal(11, .semibold))
                .foregroundStyle(active ? Color.black.opacity(0.9) : Color.signalFg.opacity(0.85))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(active ? Color.signalAccent : Color.signalCard,
                            in: RoundedRectangle(cornerRadius: 7))
                .overlay(active ? nil : RoundedRectangle(cornerRadius: 7).strokeBorder(Color.signalHairline, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Shared `TimelineFilter` drives the chips (detection-class only on iPad).
    private var filteredEntries: [TimelineEntry] { filter.apply(to: entries) }

    /// Count of the events actually shown (respects the active filter).
    private var filteredEventCount: Int {
        filteredEntries.reduce(0) { if case .event = $1 { $0 + 1 } else { $0 } }
    }

    struct FilterOption: Hashable {
        let title: String
        let detectionClass: DetectionClass?
    }

    static let filterOptions: [FilterOption] = [
        .init(title: "All", detectionClass: nil),
        .init(title: "Person", detectionClass: .person),
        .init(title: "Vehicle", detectionClass: .vehicle),
        .init(title: "Animal", detectionClass: .animal),
    ]
}

private extension View {
    func signalBottomHairline() -> some View {
        overlay(alignment: .bottom) { Rectangle().fill(Color.signalHairline).frame(height: 1) }
    }
}

#Preview("iPad large · full · dark") {
    SignalLargeLayout(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                      scrubber: MockTimelineData.viewerScrubber, capabilities: .full)
        .preferredColorScheme(.dark)
        .frame(width: 1000, height: 720)
}

#Preview("iPad large · degraded · dark") {
    SignalLargeLayout(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                      scrubber: MockTimelineData.degradedScrubber, capabilities: .degraded)
        .preferredColorScheme(.dark)
        .frame(width: 1000, height: 720)
}
