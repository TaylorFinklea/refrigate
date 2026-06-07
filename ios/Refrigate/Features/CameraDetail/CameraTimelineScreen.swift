import AVKit
import SwiftData
import SwiftUI

struct CameraTimelineScreen: View {
    let camera: Camera
    let client: FrigateClient
    let thumbnails: ThumbnailService

    @Query private var allEvents: [CachedEvent]
    @State private var viewModel: CameraTimelineViewModel
    @State private var previewPlayer: TimelinePreviewPlayer
    @State private var scrubFraction: Double
    @State private var didStart = false

    init(camera: Camera, client: FrigateClient, thumbnails: ThumbnailService) {
        self.camera = camera
        self.client = client
        self.thumbnails = thumbnails
        let model = CameraTimelineViewModel(camera: camera)
        _viewModel = State(initialValue: model)
        _previewPlayer = State(initialValue: TimelinePreviewPlayer(camera: camera.name, client: client))
        _scrubFraction = State(initialValue: model.scope.fraction(for: model.playhead))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.refL) {
            TimelinePreviewHero(
                camera: camera,
                thumbnails: thumbnails,
                previewPlayer: previewPlayer
            )
            dayControls
            TimelineLaneView(
                scope: viewModel.scope,
                scrubFraction: scrubFraction,
                markers: markers,
                blocks: availabilityBlocks,
                onSelectMarker: openMarker
            )
            Slider(
                value: Binding(
                    get: { scrubFraction },
                    set: { scrubFraction = $0 }
                ),
                in: 0...1
            ) { editing in
                if !editing {
                    viewModel.jump(toFraction: scrubFraction, previewPlayer: previewPlayer)
                }
            }
            .accessibilityLabel("Timeline position")
            metadataStatus
        }
        .task { startIfNeeded() }
        .onChange(of: viewModel.playhead) { _, playhead in
            scrubFraction = viewModel.scope.fraction(for: playhead)
        }
        .onDisappear {
            viewModel.stop()
            previewPlayer.stop()
        }
    }

    private var dayControls: some View {
        HStack {
            Button {
                viewModel.moveDay(by: -1, client: client, previewPlayer: previewPlayer)
                scrubFraction = viewModel.scope.fraction(for: viewModel.playhead)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Previous day")

            Spacer()

            VStack(spacing: Spacing.refXS) {
                Text(viewModel.scope.start.formatted(date: .abbreviated, time: .omitted))
                    .font(.refHeadline)
                Text(viewModel.playhead.formatted(date: .omitted, time: .shortened))
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button {
                viewModel.moveDay(by: 1, client: client, previewPlayer: previewPlayer)
                scrubFraction = viewModel.scope.fraction(for: viewModel.playhead)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Next day")
        }
    }

    @ViewBuilder
    private var metadataStatus: some View {
        switch viewModel.metadataPhase {
        case .idle, .loaded:
            EmptyView()
        case .loading:
            HStack(spacing: Spacing.refS) {
                ProgressView()
                Text("Loading motion")
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
            }
        case .unavailable:
            Text("No motion previews for this day")
                .font(.refCaption)
                .foregroundStyle(Color.refForegroundMuted)
        case .failed(let message):
            HStack(spacing: Spacing.refS) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Color.refDanger)
                Text(message)
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
            }
        }
    }

    private var markers: [TimelineEventMarker] {
        TimelineEventMarkerBuilder.markers(
            for: camera.name,
            in: viewModel.scope,
            events: allEvents.map { TimelineEventSource(event: $0) }
        )
    }

    private var availabilityBlocks: [TimelineRangeBlock] {
        let metadata = viewModel.previewClips.map {
            TimelineRangeBlock(
                id: $0.id,
                startTime: $0.startTime,
                endTime: $0.endTime,
                tint: .refAccent
            )
        }
        if !metadata.isEmpty { return metadata }
        return markers.map {
            TimelineRangeBlock(
                id: $0.id,
                startTime: $0.startTime,
                endTime: $0.effectiveEndTime,
                tint: .refSuccess
            )
        }
    }

    private func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        viewModel.loadMetadata(client: client)
        viewModel.loadInitialPreview(previewPlayer)
    }

    private func openMarker(_ marker: TimelineEventMarker) {
        viewModel.jump(to: marker.startTime, previewPlayer: previewPlayer)
    }
}

private struct TimelinePreviewHero: View {
    let camera: Camera
    let thumbnails: ThumbnailService
    let previewPlayer: TimelinePreviewPlayer

    var body: some View {
        ZStack {
            RefThumbnail(
                camera: camera.name,
                service: thumbnails,
                refreshInterval: 10,
                contentMode: .fit
            )
            .aspectRatio(16.0 / 9.0, contentMode: .fit)

            if let player = previewPlayer.player {
                VideoPlayer(player: player)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if let image = previewPlayer.animatedImage {
                AnimatedTimelineImageView(image: image)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            overlay
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var overlay: some View {
        switch previewPlayer.state {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView()
                .tint(.white)
                .padding(Spacing.refL)
                .refGlassOverlay(cornerRadius: 8, tint: .black.opacity(0.48))
        case .playing:
            EmptyView()
        case .unavailable:
            VStack(spacing: Spacing.refM) {
                Image(systemName: "film.stack")
                    .foregroundStyle(Color.refForegroundMuted)
                Text("No Preview Found")
                    .font(.refHeadline)
                    .foregroundStyle(.white)
                Button("Retry") { previewPlayer.retry() }
                    .refSecondaryActionButtonStyle()
            }
            .padding(Spacing.refL)
            .refGlassOverlay(cornerRadius: 8, tint: .black.opacity(0.58))
        case .failed(let message):
            VStack(spacing: Spacing.refM) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Color.refDanger)
                Text("Preview Unavailable")
                    .font(.refHeadline)
                    .foregroundStyle(.white)
                Text(message)
                    .font(.refCaption)
                    .foregroundStyle(.white.opacity(0.85))
                Button("Retry") { previewPlayer.retry() }
                    .refPrimaryActionButtonStyle()
            }
            .padding(Spacing.refL)
            .refGlassOverlay(cornerRadius: 8, tint: .black.opacity(0.58))
        }
    }
}

private struct TimelineLaneView: View {
    let scope: TimelineDayScope
    let scrubFraction: Double
    let markers: [TimelineEventMarker]
    let blocks: [TimelineRangeBlock]
    let onSelectMarker: (TimelineEventMarker) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.refSurfaceElevated)

                ForEach(blocks) { block in
                    rangeBlock(block, width: proxy.size.width)
                }

                ForEach(markers) { marker in
                    markerButton(marker, width: proxy.size.width)
                }

                playhead(width: proxy.size.width)
            }
        }
        .frame(height: 106)
    }

    private func rangeBlock(_ block: TimelineRangeBlock, width: CGFloat) -> some View {
        let start = min(scope.fraction(for: block.startTime), 0.998)
        let end = min(max(scope.fraction(for: block.endTime), start + 0.002), 1)
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(block.tint.opacity(0.38))
            .frame(width: max(3, width * (end - start)), height: 22)
            .offset(x: width * start, y: 18)
            .accessibilityLabel("Motion preview")
    }

    private func markerButton(_ marker: TimelineEventMarker, width: CGFloat) -> some View {
        let x = width * scope.fraction(for: marker.startTime)
        return Button {
            onSelectMarker(marker)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(marker.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                if let subtitle = marker.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Spacing.refS)
            .padding(.vertical, Spacing.refXS)
            .frame(minWidth: 48, maxWidth: 96, alignment: .leading)
            .refGlassCapsule(tint: Color.refAccent, interactive: true)
        }
        .buttonStyle(.plain)
        .position(x: min(max(x, 52), max(width - 52, 52)), y: 72)
        .accessibilityLabel(marker.subtitle.map { "\(marker.title), \($0)" } ?? marker.title)
    }

    private func playhead(width: CGFloat) -> some View {
        Rectangle()
            .fill(Color.refDanger)
            .frame(width: 2, height: 92)
            .offset(x: min(max(width * min(max(scrubFraction, 0), 1), 0), max(width - 2, 0)))
            .accessibilityHidden(true)
    }
}

private struct TimelineRangeBlock: Identifiable {
    let id: String
    let startTime: Date
    let endTime: Date
    let tint: Color
}

private struct AnimatedTimelineImageView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.image = image
        uiView.startAnimating()
    }
}
