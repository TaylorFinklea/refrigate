import SwiftUI

struct CameraDetailScreen: View {
    @State var viewModel: CameraDetailViewModel
    let thumbnails: ThumbnailService
    let client: FrigateClient

    @AppStorage(CameraDetailMode.storageKey) private var modeRawValue = CameraDetailMode.defaultMode.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var pausedForBackground = false
    @State private var isLiveFullScreen = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: modeBinding) {
                ForEach(CameraDetailMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Spacing.refL)
            .padding(.vertical, Spacing.refS)

            switch currentMode {
            case .timeline:
                // Recorded timeline + camera metadata, scrollable.
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.refL) {
                        CameraTimelineScreen(camera: viewModel.camera, client: client, thumbnails: thumbnails)
                        MetadataSection(camera: viewModel.camera)
                    }
                    .padding(Spacing.refL)
                }
            case .live:
                // Big, edge-to-edge, pinch-zoomable live view (camera config moves
                // to the Timeline tab so the live image gets the whole screen).
                liveView
            }
        }
        .navigationTitle(viewModel.camera.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if currentMode == .live {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.toggleMute()
                    } label: {
                        Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                    .accessibilityLabel(viewModel.muted ? "Unmute audio" : "Mute audio")
                }
            }
        }
        .onAppear {
            if currentMode == .live {
                viewModel.start()
            }
        }
        .onChange(of: currentMode) { _, mode in
            switch mode {
            case .timeline:
                viewModel.stop()
            case .live:
                viewModel.start()
            }
        }
        .onDisappear { viewModel.stop() }
        // Tear the live stream down when backgrounded so the peer connection,
        // decoder, and audio session don't leak (or get killed by iOS), and
        // re-establish it on return to the foreground.
        .onChange(of: scenePhase) { _, phase in
            guard currentMode == .live else { return }
            switch phase {
            case .background:
                viewModel.stop()
                pausedForBackground = true
            case .active:
                // Only restart after a real background round-trip — a transient
                // .inactive (Control Center / notification pulldown, app-switcher
                // peek) returns to .active without a .background and must NOT
                // restart (which would double-start the stream).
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

    private var currentMode: CameraDetailMode {
        CameraDetailMode.persisted(rawValue: modeRawValue)
    }

    private var modeBinding: Binding<CameraDetailMode> {
        Binding(
            get: { currentMode },
            set: { modeRawValue = $0.rawValue }
        )
    }

    /// The focused live view: a width-filling, pinch-zoomable 16:9 surface that
    /// uses the whole screen below the picker (Apple-Home style). Double-tap or
    /// pinch to zoom in; the corner button goes truly fullscreen (hides the bars).
    private var liveView: some View {
        ZStack {
            Color.black
            // Snapshot polled every 5s sits behind the live video. During WebRTC
            // negotiation (~500ms on hardware) the user sees the latest still
            // instead of a black void; once frames arrive the Metal view covers
            // it. On the Simulator — which can't decode WebRTC H.264 — the still
            // stays so the user still sees something useful.
            RefThumbnail(
                camera: viewModel.camera.name,
                service: thumbnails,
                refreshInterval: 5,
                contentMode: .fit
            )
            .aspectRatio(16.0/9.0, contentMode: .fit)
            // Pinch-zoomable live surface. Removed while the fullscreen cover is
            // up — the player's UIView is a single instance that can't be hosted
            // in both at once.
            if !isLiveFullScreen {
                ZoomableContainer {
                    VideoSurface(viewProvider: { viewModel.playerView })
                        .aspectRatio(16.0/9.0, contentMode: .fit)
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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZoomableContainer {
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
