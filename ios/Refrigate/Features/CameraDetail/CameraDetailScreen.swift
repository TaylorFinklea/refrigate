import SwiftUI

struct CameraDetailScreen: View {
    @State var viewModel: CameraDetailViewModel
    let thumbnails: ThumbnailService

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                videoSurface
                MetadataSection(camera: viewModel.camera)
            }
            .padding(Spacing.refL)
        }
        .refreshable { viewModel.restart() }
        .navigationTitle(viewModel.camera.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.toggleMute()
                } label: {
                    Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .accessibilityLabel(viewModel.muted ? "Unmute audio" : "Mute audio")
            }
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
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
                        .buttonStyle(.borderedProminent)
                }
                .accessibilityHint(reason)
                .padding(Spacing.refL)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
