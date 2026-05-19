import SwiftUI

struct CameraDetailScreen: View {
    @State var viewModel: CameraDetailViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                videoSurface
                MetadataSection(camera: viewModel.camera)
            }
            .padding(Spacing.refL)
        }
        .navigationTitle(viewModel.camera.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: Spacing.refS) {
                    Button {
                        viewModel.togglePreference()
                    } label: {
                        Image(systemName: viewModel.preferWebRTC ? "bolt.fill" : "bolt.slash")
                    }
                    Button {
                        viewModel.toggleMute()
                    } label: {
                        Image(systemName: viewModel.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                }
            }
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var videoSurface: some View {
        ZStack {
            VideoSurface(viewProvider: { viewModel.playerView })
                .aspectRatio(16.0/9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if case .connecting = viewModel.streamState {
                ProgressView().tint(.white)
            }
            if case .failed(let reason) = viewModel.streamState {
                VStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text(reason).font(.refCaption).foregroundStyle(.white)
                }
                .padding(Spacing.refL)
                .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
