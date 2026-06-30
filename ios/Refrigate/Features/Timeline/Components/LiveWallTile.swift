import SwiftUI

/// A live-wall tile: one camera's live WebRTC stream with a snapshot fallback
/// behind it. Owns its OWN view model (separate from the detail screen's cache,
/// so the player's UIView is never hosted in two places) and runs the stream
/// only while on screen — LazyVGrid + start/stop-on-appear keeps the number of
/// concurrent live decoders bounded to roughly what's visible.
@MainActor
struct LiveWallTile: View {
    let status: CameraStatus
    var snapshotURL: URL?
    var thumbnails: ThumbnailService?
    var onSelect: () -> Void

    @State private var viewModel: CameraDetailViewModel

    init(status: CameraStatus,
         makeViewModel: (CameraStatus) -> CameraDetailViewModel,
         snapshotURL: URL? = nil,
         thumbnails: ThumbnailService? = nil,
         onSelect: @escaping () -> Void = {}) {
        self.status = status
        self.snapshotURL = snapshotURL
        self.thumbnails = thumbnails
        self.onSelect = onSelect
        _viewModel = State(initialValue: makeViewModel(status))
    }

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                Color.black
                // Snapshot ONLY as the pre-roll/fallback (it scale-fills, so it can
                // crop a non-16:9 camera). Once the live video is playing we hide it,
                // so the full-frame (aspect-fit) WebRTC view sits on clean black bars
                // instead of the cropped still peeking around it (the "cut off" look).
                if viewModel.streamState != .playing {
                    SignalSnapshot(url: snapshotURL, thumbnails: thumbnails, maxHeight: 480)
                }
                VideoSurface(viewProvider: { viewModel.playerView })
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                if case .connecting = viewModel.streamState {
                    ProgressView().tint(.white)
                }
                overlay
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.signalHairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        // Live only while visible — LazyVGrid releases off-screen tiles, so this
        // bounds the concurrent stream count without an explicit cap.
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var overlay: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if status.isLive {
                    HStack(spacing: 4) {
                        GlowDot(color: .signalLive, size: 5)
                        Text("LIVE").font(.signalMono(9)).foregroundStyle(Color.signalLive)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.black.opacity(0.45), in: Capsule())
                }
            }
            Spacer()
            HStack {
                Text(status.displayName)
                    .font(.signal(12, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 1)
                Spacer()
            }
        }
        .padding(8)
    }
}
