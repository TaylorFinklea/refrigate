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
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (TimelineEvent) -> URL? = { _ in nil }

    @State private var filter: DetectionFilter = .all

    private var focusedCamera: String { cameras.first(where: \.isLive)?.displayName ?? cameras.first?.displayName ?? "Camera" }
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
            RadialGradient.signalViewer
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            HStack(spacing: 9) {
                Text(focusedCamera).font(.signal(18, .semibold)).foregroundStyle(.white)
                viewerPill
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Image(systemName: "play.fill")
                .font(.system(size: 24)).foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var viewerPill: some View {
        HStack(spacing: 6) {
            GlowDot(color: capabilities.hasRecordings ? .signalRecording : .signalAccent, size: 7, glows: false)
            Text(capabilities.hasRecordings ? "REC · 1:52 PM" : "Event clip · 1:52 PM")
                .font(.signalMono(11)).foregroundStyle(capabilities.hasRecordings ? .signalRecording : .signalAccent)
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
            (capabilities.hasRecordings ? Color.signalRecording : .signalAccent).opacity(0.35), lineWidth: 1))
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
            if capabilities.hasRecordings {
                TimeScrubber(model: scrubber, height: 46, knobSize: 26)
            } else {
                DegradedScrubberTrack(message: "Continuous recording unavailable — jump between events")
            }
        }
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 18)
        .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x16 / 255))
        .signalTopHairline()
    }

    private var transport: some View {
        HStack(spacing: 16) {
            Image(systemName: "backward.end.fill").font(.system(size: 16)).foregroundStyle(.white)
            Image(systemName: "pause.fill").font(.system(size: 16)).foregroundStyle(.black)
                .frame(width: 40, height: 40).background(.white, in: RoundedRectangle(cornerRadius: 11))
            Image(systemName: "forward.end.fill").font(.system(size: 16)).foregroundStyle(.white)
            HStack(spacing: 6) {
                GlowDot(color: .signalLive, size: 7)
                Text("Jump to Live").font(.signal(11, .semibold)).foregroundStyle(.signalLive)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.signalLive.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
        }
        // Keep the transport at its intrinsic width so the chips row never
        // compresses "Jump to Live" into a wrapped column.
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
                    ForEach(DetectionFilter.allCases, id: \.self) { option in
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

    private func filterChip(_ option: DetectionFilter) -> some View {
        let active = option == filter
        return Button { filter = option } label: {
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

    private var filteredEntries: [TimelineEntry] {
        guard let klass = filter.detectionClass else { return entries }
        return entries.filter { entry in
            switch entry {
            case .event(let e): e.detectionClass == klass
            case .gap: false
            }
        }
    }

    /// Count of the events actually shown (respects the active filter).
    private var filteredEventCount: Int {
        filteredEntries.reduce(0) { if case .event = $1 { $0 + 1 } else { $0 } }
    }

    enum DetectionFilter: CaseIterable, Hashable {
        case all, person, vehicle, animal
        var title: String {
            switch self {
            case .all: "All"; case .person: "Person"; case .vehicle: "Vehicle"; case .animal: "Animal"
            }
        }
        /// nil for `.all` (no single lane) — callers treat nil as "no filter".
        var detectionClass: DetectionClass? {
            switch self {
            case .all: nil
            case .person: .person
            case .vehicle: .vehicle
            case .animal: .animal
            }
        }
    }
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
