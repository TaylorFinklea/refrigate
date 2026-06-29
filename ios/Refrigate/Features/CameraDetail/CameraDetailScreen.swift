import SwiftUI

/// Unified camera surface (Apple-Home style): one big view that is LIVE by
/// default, with an always-present bottom footage scrubber. Scrubbing into the
/// past swaps the main surface to recorded HLS playback; the LIVE pill returns
/// to the live stream. No tabs.
struct CameraDetailScreen: View {
    @State private var viewModel: CameraDetailViewModel
    @State private var scrubberVM: CameraScrubberViewModel
    let thumbnails: ThumbnailService
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    /// When set (e.g. opened from the Review feed), the surface opens directly in
    /// recorded playback at this moment instead of live.
    let initialRecordedDate: Date?

    @AppStorage("timelineDefaultWindowSeconds") private var defaultWindow: Double = 7200
    @Environment(\.scenePhase) private var scenePhase
    @State private var pausedForBackground = false
    @State private var isLiveFullScreen = false
    @State private var surfaceMode: Surface = .live
    @State private var lastThumbUpdate: Date?
    /// Showing the during-drag low-res motion preview over the main surface.
    @State private var previewActive = false
    /// One pinch-zoom transform shared across the live, recorded, and preview
    /// surfaces — magnify into a spot and scrubbing keeps you zoomed there.
    @State private var imageScale: CGFloat = 1
    @State private var imageOffset: CGSize = .zero
    /// Save-clip (custom-range export) flow on the recorded surface.
    @State private var showExportOptions = false
    @State private var exportClip: ExportClip?

    private enum Surface { case live, recorded }
    /// Identifiable wrapper so a chosen export range can drive `.fullScreenCover(item:)`.
    private struct ExportClip: Identifiable { let id = UUID(); let url: URL }
    /// One-shot guard so the initial recorded jump only happens on first appear.
    @State private var didApplyInitialRecorded = false

    init(viewModel: CameraDetailViewModel, thumbnails: ThumbnailService, client: FrigateClient,
         interceptor: ReloginInterceptor, initialRecordedDate: Date? = nil) {
        _viewModel = State(initialValue: viewModel)
        _scrubberVM = State(initialValue: CameraScrubberViewModel(
            camera: viewModel.camera, client: client, interceptor: interceptor))
        self.thumbnails = thumbnails
        self.client = client
        self.interceptor = interceptor
        self.initialRecordedDate = initialRecordedDate
    }

    var body: some View {
        VStack(spacing: 0) {
            mainSurface
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { previewOverlay }
            bottomBar
        }
        .background(Color.black)
        .navigationTitle(viewModel.camera.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // One mute control for the whole surface (live + recorded). Recorded
            // ignored the mute before, so muted-live + scrub-to-recording leaked sound.
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    toggleMute()
                } label: {
                    Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .accessibilityLabel(viewModel.muted ? "Unmute audio" : "Mute audio")
            }
        }
        .task { scrubberVM.load() }
        // Live by default — tapping a camera means "show me this camera, now." But
        // when opened from the Review feed, jump straight to that recorded moment.
        .onAppear {
            if let initialRecordedDate, !didApplyInitialRecorded {
                didApplyInitialRecorded = true
                enterRecorded(initialRecordedDate)
            } else if surfaceMode == .live {
                viewModel.start()
            }
        }
        .onDisappear {
            // Don't leave the audio session on .playback for the next screen.
            if surfaceMode == .recorded { configureAudio(forRecorded: false) }
            viewModel.stop()
            scrubberVM.stop()
        }
        // Tear the live stream down when backgrounded so the peer connection,
        // decoder, and audio session don't leak; re-establish on return. Only
        // relevant while showing live — recorded AVPlayer pauses on its own.
        // Hand off from the scrub preview to the full recording: keep the preview
        // overlay up until the recorded player is actually playing (or fails), so
        // there's no black gap on release.
        .onChange(of: scrubberVM.player?.state) { _, state in
            switch state {
            case .playing, .failed:
                // Hide the overlay but keep the preview player WARM so the next
                // drag is instant instead of re-generating the preview MP4.
                previewActive = false
            default:
                break
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard surfaceMode == .live else { return }
            switch phase {
            case .background:
                viewModel.stop()
                pausedForBackground = true
            case .active:
                if pausedForBackground {
                    pausedForBackground = false
                    viewModel.start()
                }
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }

    @ViewBuilder
    private var mainSurface: some View {
        switch surfaceMode {
        case .live:
            liveView
        case .recorded:
            recordedView
        }
    }

    /// The low-res motion preview shown over the main surface while dragging the
    /// scrubber. Only rendered once the preview has a decodable frame, so it never
    /// flashes black; non-interactive so it doesn't eat the scrubber's drag.
    @ViewBuilder
    private var previewOverlay: some View {
        if previewActive, let preview = scrubberVM.previewPlayer {
            ZStack {
                if preview.isReady {
                    Color.black
                    // Fill the width — Frigate's preview.mp4 aspect can differ from
                    // 16:9 and would otherwise pillarbox narrower than the live/recorded.
                    RecordedPlayerLayer(player: preview.player, videoGravity: .resizeAspectFill)
                        // Mirror the shared pinch-zoom (scale + pan) so the preview
                        // stays magnified into the same spot you're viewing — the
                        // overlay is non-interactive, so it reflects but doesn't drive.
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .scaleEffect(imageScale)
                        .offset(imageOffset)
                        .clipped()
                } else {
                    // Loading/failed: a translucent scrim over the live view (not
                    // full black) + the diagnostic status so we can see whether the
                    // preview even loads, and why it doesn't.
                    Color.black.opacity(0.35)
                    switch preview.state {
                    case .loading:
                        ProgressView().tint(.white)
                    case .failed(let reason):
                        Text("Preview unavailable · \(reason)")
                            .font(.signal(11))
                            .foregroundStyle(.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(Spacing.refL)
                    case .ready:
                        EmptyView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) {
                Text(previewBadgeText(preview.state))
                    .font(.signal(10, .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.black.opacity(0.5), in: Capsule())
                    .padding(Spacing.refM)
            }
        }
    }

    private func previewBadgeText(_ state: PreviewPlayer.State) -> String {
        switch state {
        case .loading: return "PREVIEW · loading"
        case .ready: return "PREVIEW"
        case .failed: return "PREVIEW · unavailable"
        }
    }

    // MARK: - Live

    /// The focused live view: a width-filling, pinch-zoomable 16:9 surface that
    /// uses the whole area above the scrubber (Apple-Home style). Double-tap or
    /// pinch to zoom; the corner button goes truly fullscreen (hides the bars).
    private var liveView: some View {
        ZStack {
            Color.black
            // Snapshot polled every 5s sits behind the live video. During WebRTC
            // negotiation (~500ms on hardware) the user sees the latest still
            // instead of a black void; once frames arrive the Metal view covers
            // it. On the Simulator — which can't decode WebRTC H.264 — the still
            // stays so the user still sees something useful. The poll also feeds
            // the "updated Ns ago" badge below.
            RefThumbnail(
                camera: viewModel.camera.name,
                service: thumbnails,
                refreshInterval: 5,
                contentMode: .fit,
                lastUpdatedAt: $lastThumbUpdate
            )
            .aspectRatio(16.0/9.0, contentMode: .fit)
            // Pinch-zoomable live surface. Removed while the fullscreen cover is
            // up — the player's UIView is a single instance that can't be hosted
            // in both at once.
            if !isLiveFullScreen {
                ZoomableContainer(aspectRatio: 16.0 / 9.0, fillWhenZoomed: true,
                                  scale: $imageScale, offset: $imageOffset) {
                    VideoSurface(viewProvider: { viewModel.playerView })
                }
            }
            if case .connecting = viewModel.streamState {
                ProgressView().tint(.white)
            }
            if case .failed(let reason) = viewModel.streamState {
                VStack(spacing: Spacing.refM) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text("Live Stream Unavailable")
                        .font(.refHeadline)
                        .foregroundStyle(.white)
                    Text("Showing the latest snapshot.")
                        .font(.refCaption)
                        .foregroundStyle(.white.opacity(0.85))
                    Button("Retry") { viewModel.restart() }
                        .refPrimaryActionButtonStyle()
                }
                .accessibilityHint(reason)
                .padding(Spacing.refL)
                .refGlassOverlay(cornerRadius: 8, tint: .black.opacity(0.58))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipped()
        // "Updated Ns ago" — taps the thumbnail snapshot age, ticking every
        // second; tap it to toggle the exact time.
        .overlay(alignment: .topLeading) {
            ThumbnailUpdateBadge(updatedAt: lastThumbUpdate)
                .padding(Spacing.refM)
        }
        .overlay(alignment: .bottomTrailing) {
            if !isFailed {
                Button {
                    isLiveFullScreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.refHeadline)
                        .foregroundStyle(.white)
                        .padding(Spacing.refS)
                        .refGlassCircle(tint: .black.opacity(0.46), interactive: true)
                }
                .accessibilityLabel("Fullscreen")
                .padding(Spacing.refM)
            }
        }
        .fullScreenCover(isPresented: $isLiveFullScreen) {
            LiveFullScreenView(
                viewProvider: { viewModel.playerView },
                streamState: viewModel.streamState,
                muted: viewModel.muted,
                onToggleMute: { viewModel.toggleMute() },
                onClose: { isLiveFullScreen = false }
            )
        }
    }

    // MARK: - Recorded

    /// Recorded HLS playback in the main surface, reached by scrubbing the bottom
    /// strip into the past. The LIVE pill returns to the live stream.
    private var recordedView: some View {
        ZStack {
            Color.black
            if let player = scrubberVM.player {
                ZoomableContainer(aspectRatio: 16.0 / 9.0, fillWhenZoomed: true,
                                  scale: $imageScale, offset: $imageOffset) {
                    RecordedPlayerLayer(player: player.player)
                }
            }
            if case .failed(let message)? = scrubberVM.player?.state {
                VStack(spacing: Spacing.refM) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text("Couldn't Play Recording")
                        .font(.refHeadline)
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.refCaption)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                }
                .padding(Spacing.refL)
                .refGlassOverlay(cornerRadius: 8, tint: .black.opacity(0.58))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipped()
        .overlay(alignment: .topLeading) { recStamp }
        .overlay(alignment: .topTrailing) { exportButton }
        .overlay(alignment: .bottomLeading) { playPauseButton }
        .overlay(alignment: .bottomTrailing) { livePill }
        .confirmationDialog("Save a clip centered on this moment",
                            isPresented: $showExportOptions, titleVisibility: .visible) {
            ForEach(exportDurations, id: \.seconds) { option in
                Button(option.label) { exportClip = ExportClip(url: exportClipURL(duration: option.seconds)) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(item: $exportClip) { clip in
            SignalClipPlayerView(clipURL: clip.url, onClose: { exportClip = nil })
        }
    }

    /// Save/share a recording clip of a fixed duration centered on the playhead.
    /// Reuses SignalClipPlayerView, which downloads + plays it and offers Share.
    @ViewBuilder
    private var exportButton: some View {
        if scrubberVM.player != nil {
            Button { showExportOptions = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.refHeadline)
                    .foregroundStyle(.white)
                    .padding(Spacing.refS)
                    .refGlassCircle(tint: .black.opacity(0.46), interactive: true)
            }
            .accessibilityLabel("Save clip")
            .padding(Spacing.refM)
        }
    }

    private var exportDurations: [(label: String, seconds: TimeInterval)] {
        [("30 seconds", 30), ("1 minute", 60), ("5 minutes", 300), ("15 minutes", 900)]
    }

    private func exportClipURL(duration: TimeInterval) -> URL {
        let center = scrubberVM.playheadDate ?? Date()
        let half = duration / 2
        return client.recordingClipURL(camera: viewModel.camera.name,
                                       start: center.addingTimeInterval(-half),
                                       end: center.addingTimeInterval(half))
    }

    @ViewBuilder
    private var playPauseButton: some View {
        if let player = scrubberVM.player, player.state == .playing || player.state == .paused {
            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.state == .paused ? "play.fill" : "pause.fill")
                    .font(.refHeadline)
                    .foregroundStyle(.white)
                    .padding(Spacing.refS)
                    .refGlassCircle(tint: .black.opacity(0.46), interactive: true)
            }
            .accessibilityLabel(player.state == .paused ? "Play" : "Pause")
            .padding(Spacing.refM)
        }
    }

    private var recStamp: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.signalRecording).frame(width: 6, height: 6)
            Text(recStampText)
                .font(.signalMono(10))
                .foregroundStyle(Color.signalRecording)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.5), in: Capsule())
        .padding(Spacing.refM)
        .accessibilityLabel("Playing recording")
    }

    private var recStampText: String {
        let date = scrubberVM.playheadDate ?? Date()
        return "REC · \(date.formatted(.dateTime.hour().minute()))"
    }

    private var livePill: some View {
        Button(action: returnToLive) {
            HStack(spacing: 5) {
                Circle().fill(Color.signalLive).frame(width: 6, height: 6)
                Text("LIVE")
                    .font(.signal(11, .semibold))
                    .foregroundStyle(Color.signalLive)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.5), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Return to live")
        .padding(Spacing.refM)
    }

    // MARK: - Bottom scrubber

    @ViewBuilder
    private var bottomBar: some View {
        switch scrubberVM.phase {
        case .ready:
            if let window = scrubberVM.footageWindow {
                ZoomableScrubber(
                    spans: scrubberVM.footageSpans,
                    events: scrubberVM.footageEvents,
                    dayRange: window,
                    defaultSpan: defaultWindow,
                    onScrub: { date, isFinal in
                        if isFinal {
                            enterRecorded(date)
                        } else {
                            previewActive = true
                            scrubberVM.previewSeek(to: date)
                        }
                    },
                    onLive: returnToLive,
                    playheadDate: surfaceMode == .recorded ? scrubberVM.playheadDate : nil
                )
                .padding(.horizontal, Spacing.refM)
                .padding(.top, Spacing.refS)
                .padding(.bottom, Spacing.refM)
                .background(Color.black)
            }
        case .loading:
            scrubberStatus("Loading footage…", showSpinner: true)
        case .empty:
            scrubberStatus("No recorded footage today")
        case .failed(let message):
            scrubberStatus(message)
        }
    }

    private func scrubberStatus(_ text: String, showSpinner: Bool = false) -> some View {
        HStack(spacing: Spacing.refS) {
            if showSpinner { ProgressView().controlSize(.small).tint(.white) }
            Text(text)
                .font(.refCaption)
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.refM)
        .background(Color.black)
    }

    // MARK: - Mode transitions

    /// Scrub into the past → recorded playback. Stop the live stream first so the
    /// WebRTC decoder/peer connection is freed while recorded HLS plays.
    /// One mute control for the whole surface. Live = the WebRTC coordinator;
    /// recorded = the AVPlayer; preview is always silent.
    private func toggleMute() {
        viewModel.toggleMute()
        scrubberVM.player?.setMuted(viewModel.muted)
    }

    private func enterRecorded(_ date: Date) {
        viewModel.stop()
        configureAudio(forRecorded: true)
        scrubberVM.seek(to: date)
        scrubberVM.player?.setMuted(viewModel.muted)
        surfaceMode = .recorded
    }

    private func returnToLive() {
        // Idempotent: the now-anchored chips call this even when already live.
        guard surfaceMode == .recorded else { return }
        scrubberVM.stopPlayback()
        scrubberVM.endPreview()
        previewActive = false
        configureAudio(forRecorded: false)
        surfaceMode = .live
        viewModel.start()
    }

    /// Switch the shared (WebRTC-owned) audio session between recorded-media and
    /// live-call routing, off the main thread (the RTCAudioSession config lock
    /// blocks). Recorded playback uses `.playback`; restoring `.playAndRecord` on
    /// every exit from recorded mode (return-to-live AND disappear) keeps live
    /// audio from being left on the wrong category.
    private func configureAudio(forRecorded recorded: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            if recorded {
                AppAudioSessionConfigurator.prepareForRecordedPlaybackIfPossible()
            } else {
                AppAudioSessionConfigurator.prepareForLiveAudioIfPossible()
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = viewModel.streamState { return true }
        return false
    }
}

/// Fullscreen, pinch-zoomable host for the live stream. Hosts the same player
/// UIView the inline surface uses (which is why the inline one is removed while
/// this is up). Landscape works via device rotation — the app declares no
/// orientation lock.
private struct LiveFullScreenView: View {
    let viewProvider: () -> UIView
    let streamState: StreamState
    let muted: Bool
    let onToggleMute: () -> Void
    let onClose: () -> Void

    // Fullscreen has its own pinch-zoom — independent of the inline surface's.
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZoomableContainer(scale: $scale, offset: $offset) {
                VideoSurface(viewProvider: viewProvider)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
            }
            if case .failed = streamState {
                VStack(spacing: Spacing.refS) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.refDanger)
                    Text("Live Stream Unavailable").font(.refHeadline).foregroundStyle(.white)
                }
            }
            VStack {
                HStack {
                    fullScreenButton(systemImage: "xmark", label: "Close fullscreen", action: onClose)
                    Spacer()
                    fullScreenButton(
                        systemImage: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        label: muted ? "Unmute audio" : "Mute audio",
                        action: onToggleMute
                    )
                }
                .padding()
                Spacer()
            }
        }
    }

    private func fullScreenButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.refHeadline)
                .foregroundStyle(.white)
                .padding(Spacing.refS)
                .refGlassCircle(tint: .black.opacity(0.46), interactive: true)
        }
        .accessibilityLabel(label)
    }
}
