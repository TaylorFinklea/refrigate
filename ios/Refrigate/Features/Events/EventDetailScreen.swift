import SwiftUI
import AVKit

struct EventDetailScreen: View {
    let event: CachedEvent
    let snapshotURL: URL
    let clipURL: URL
    /// Deletes the event on the server + local cache; returns whether it
    /// succeeded. When nil, the delete affordance is hidden (e.g. deep-link
    /// detail before the parent can supply the action).
    var onDelete: (() async -> Bool)? = nil

    @State private var snapshot: UIImage?
    @State private var clipPlayer: ClipPlayer?
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                media
                if let shareURL = clipPlayer?.shareURL {
                    ShareLink(item: shareURL) {
                        Label("Share Clip", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .refSecondaryActionButtonStyle()
                }
                detectionCard
                if onDelete != nil {
                    deleteButton
                }
            }
            .padding(Spacing.refL)
        }
        .navigationTitle(event.displayLabel)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSnapshot() }
        .onDisappear { clipPlayer?.stop() }
        .confirmationDialog("Delete this event?", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            Button("Delete Event", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the event and its clip from Frigate. It can't be undone.")
        }
        .alert("Couldn't delete the event", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The event couldn't be deleted. Check your connection and try again.")
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showingDeleteConfirm = true
        } label: {
            if isDeleting {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Label("Delete Event", systemImage: "trash").frame(maxWidth: .infinity)
            }
        }
        .refSecondaryActionButtonStyle()
        .tint(Color.refDanger)
        .disabled(isDeleting)
    }

    private func delete() {
        Task {
            isDeleting = true
            let ok = await onDelete?() ?? false
            isDeleting = false
            // On success the parent clears the selection and this view dismisses;
            // on failure it stays put and surfaces the error.
            if !ok { deleteFailed = true }
        }
    }

    @ViewBuilder
    private var media: some View {
        if let clipPlayer {
            clipView(clipPlayer)
        } else {
            snapshotView
        }
    }

    @ViewBuilder
    private func clipView(_ clip: ClipPlayer) -> some View {
        switch clip.state {
        case .loading:
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.refSurfaceElevated)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                VStack(spacing: Spacing.refS) {
                    ProgressView()
                    Text("Downloading clip…")
                        .font(.refCaption)
                        .foregroundStyle(Color.refForegroundMuted)
                }
            }
        case .playing:
            if let player = clip.player {
                // AVPlayerViewController (via ClipPlayerView) gives a fullscreen
                // button + scrubber the SwiftUI VideoPlayer lacks.
                ClipPlayerView(player: player)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        case .failed(let reason):
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.refSurfaceElevated)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                VStack(spacing: Spacing.refS) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Color.refDanger)
                    Text("Clip failed to play")
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                    #if targetEnvironment(simulator)
                    Text("The iOS Simulator can't decode high-resolution camera footage. This clip should play on a physical device.")
                        .font(.refCaption)
                        .foregroundStyle(Color.refForegroundMuted)
                        .multilineTextAlignment(.center)
                    #else
                    Text(reason)
                        .font(.refCaption)
                        .foregroundStyle(Color.refForegroundMuted)
                        .multilineTextAlignment(.center)
                    #endif
                    HStack(spacing: Spacing.refM) {
                        Button("Try Again") {
                            // Re-instantiate the player so the download +
                            // re-mux pipeline runs again. The old instance
                            // is dropped after stop() removes its temp
                            // files.
                            clipPlayer?.stop()
                            clipPlayer = ClipPlayer(clipURL: clipURL)
                        }
                        .refPrimaryActionButtonStyle()
                        Button("Show Snapshot") {
                            // Drop back to the still — for the simulator
                            // case, or just when the user wants the photo
                            // and doesn't care about video right now.
                            clipPlayer?.stop()
                            clipPlayer = nil
                        }
                        .refSecondaryActionButtonStyle()
                    }
                    .padding(.top, Spacing.refS)
                }
                .padding(Spacing.refL)
            }
        }
    }

    private var snapshotView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.refSurfaceElevated)
                .aspectRatio(16.0/9.0, contentMode: .fit)
            if let snapshot {
                Image(uiImage: snapshot)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ProgressView()
            }
            if event.hasClip {
                Button {
                    // ClipPlayer downloads + auto-plays on init.
                    clipPlayer = ClipPlayer(clipURL: clipURL)
                } label: {
                    Label("Play Clip", systemImage: "play.circle.fill")
                        .font(.refHeadline)
                        .padding(Spacing.refM)
                        .foregroundStyle(.white)
                        .refGlassCapsule(tint: .black.opacity(0.46), interactive: true)
                }
            }
        }
        // Share button overlaid on the snapshot — previously this lived in
        // `.toolbar { ToolbarItem(placement: .topBarTrailing) }` but that
        // placement is silently consumed by iOS 26's sidebarAdaptable
        // TabView when the view is in a NavigationSplitView detail column,
        // so the share affordance never rendered on iPad. An overlaid
        // button works on both form factors and is more discoverable
        // (you can see exactly what you're sharing).
        .overlay(alignment: .topTrailing) {
            if let snapshot {
                ShareLink(
                    item: Image(uiImage: snapshot),
                    preview: SharePreview(
                        event.displayLabel,
                        image: Image(uiImage: snapshot)
                    )
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.refHeadline)
                        .foregroundStyle(.white)
                        .padding(Spacing.refS)
                        .refGlassCircle(tint: .black.opacity(0.46), interactive: true)
                }
                .padding(Spacing.refM)
            }
        }
    }

    private var detectionCard: some View {
        RefCard {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                Text("Detection").font(.refHeadline)
                RefMetricRow(label: "Camera", value: event.camera)
                RefMetricRow(label: "Object", value: event.displayLabel)
                if let subLabel = event.subLabel {
                    RefMetricRow(label: "Sub-label", value: subLabel)
                }
                RefMetricRow(label: "Score", value: "\(Int((event.score * 100).rounded()))%")
                RefMetricRow(label: "Started", value: event.startTime.formatted(date: .abbreviated, time: .standard))
                if let duration = event.duration {
                    RefMetricRow(label: "Duration", value: "\(Int(duration.rounded()))s")
                } else {
                    RefMetricRow(label: "Duration", value: "In progress")
                }
                if !event.zones.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.refS) {
                        Text("Zones").font(.refBody).foregroundStyle(Color.refForegroundMuted)
                        RefGlassGroup(spacing: Spacing.refS) {
                            HStack {
                                ForEach(event.zones, id: \.self) { zone in
                                    RefChip(text: zone)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func loadSnapshot() async {
        let request = URLRequest(url: snapshotURL, timeoutInterval: 10)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let image = UIImage(data: data) else { return }
        snapshot = image
    }
}
