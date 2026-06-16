import SwiftUI
import AVKit

/// Full-screen event-clip player for the Signal Event Detail.
///
/// Reuses the `ClipPlayer` download/re-mux pipeline (see `EventClipPlayer.swift`):
/// the player is created in `init`, downloads + auto-plays the clip, and is torn
/// down on disappear. The presentation mirrors `EventDetailScreen`'s clip view —
/// it switches on `clip.state` and hands `clip.player` to AVKit once ready.
struct SignalClipPlayerView: View {
    let clipURL: URL
    var onClose: () -> Void = {}

    @State private var clip: ClipPlayer

    init(clipURL: URL, onClose: @escaping () -> Void = {}) {
        self.clipURL = clipURL
        self.onClose = onClose
        _clip = State(initialValue: ClipPlayer(clipURL: clipURL))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            content

            closeButton
        }
        .onDisappear { clip.stop() }
    }

    @ViewBuilder
    private var content: some View {
        switch clip.state {
        case .loading:
            VStack(spacing: Spacing.refM) {
                ProgressView().tint(.signalAccent)
                Text("Loading clip…")
                    .font(.signal(12))
                    .foregroundStyle(.signalMuted)
            }
        case .playing:
            if let player = clip.player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }
        case .failed(let msg):
            VStack(spacing: Spacing.refM) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28))
                    .foregroundStyle(.signalDanger)
                Text("Couldn't play clip")
                    .font(.signal(15, .semibold))
                    .foregroundStyle(.signalFg)
                Text(msg)
                    .font(.signal(11))
                    .foregroundStyle(.signalMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(Spacing.refXL)
        }
    }

    private var closeButton: some View {
        VStack {
            HStack {
                Button(action: onClose) {
                    chrome("xmark")
                }
                Spacer()
                // The re-muxed durable MP4 becomes shareable once the clip loads.
                if let shareURL = clip.shareURL {
                    ShareLink(item: shareURL) { chrome("square.and.arrow.up") }
                }
            }
            Spacer()
        }
        .padding(Spacing.refM)
    }

    private func chrome(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.signal(15, .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color.black.opacity(0.45), in: Circle())
            .contentShape(Circle())
    }
}

// No #Preview: `ClipPlayer.init` immediately starts a network download +
// AVFoundation re-mux on a background Task, which is unsafe to run in the
// SwiftUI preview canvas.
