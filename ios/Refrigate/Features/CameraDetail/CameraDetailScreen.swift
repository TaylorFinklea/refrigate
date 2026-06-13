import SwiftUI

struct CameraDetailScreen: View {
    @State var viewModel: CameraDetailViewModel
    let thumbnails: ThumbnailService
    let client: FrigateClient

    @AppStorage(CameraDetailMode.storageKey) private var modeRawValue = CameraDetailMode.defaultMode.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var pausedForBackground = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                Picker("Mode", selection: modeBinding) {
                    ForEach(CameraDetailMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch currentMode {
                case .timeline:
                    CameraTimelineScreen(camera: viewModel.camera, client: client, thumbnails: thumbnails)
                case .live:
                    videoSurface
                }

                MetadataSection(camera: viewModel.camera)
            }
            .padding(Spacing.refL)
        }
        .refreshable {
            if currentMode == .live {
                viewModel.restart()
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

    private var videoSurface: some View {
        ZStack {
            // Snapshot polled every 5s sits behind the live video. During
            // WebRTC negotiation (~500ms on hardware) the user sees the
            // latest still instead of a black void; once frames arrive the
            // Metal view covers it. On the iOS Simulator — which can't
            // decode WebRTC H.264 frames — the still stays visible so the
            // user still sees something useful instead of suspecting the
            // app is broken.
            RefThumbnail(
                camera: viewModel.camera.name,
                service: thumbnails,
                refreshInterval: 5,
                contentMode: .fit
            )
            .aspectRatio(16.0/9.0, contentMode: .fit)
            VideoSurface(viewProvider: { viewModel.playerView })
                .aspectRatio(16.0/9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
    }
}
