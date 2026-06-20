import SwiftUI

/// Compact, mono-accented event detail. Media, the score/zone facts, an
/// "Around this time" mini-filmstrip, and the jump actions.
struct SignalEventDetailScreen: View {
    let event: TimelineEvent
    var snapshotURL: URL? = nil
    var clipURL: URL? = nil
    var thumbnails: ThumbnailService? = nil
    var onBack: () -> Void = {}
    var onGoLive: () -> Void = {}
    var onOpenTimeline: () -> Void = {}
    /// Returns true on success; the screen pops itself on a confirmed delete.
    var onDelete: () async -> Bool = { true }

    @State private var showingClip = false
    @State private var confirmingDelete = false
    @State private var deleteFailed = false
    @State private var snapshotImage: UIImage?

    /// The event's day, relative where natural — replaces a hardcoded "Today"
    /// that mislabeled older events opened from the feed or a deep link.
    private var dayLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(event.start) { return "Today" }
        if calendar.isDateInYesterday(event.start) { return "Yesterday" }
        return event.start.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    media
                    Text("\(event.camera) · \(event.zone) · \(dayLabel) \(event.timeText)")
                        .font(.signalMono(10, .medium))
                        .foregroundStyle(Color.signalMuted)
                        .padding(.top, 10)
                    metaGrid.padding(.top, 11)
                    aroundThisTime.padding(.top, 12)
                    actions.padding(.top, 13)
                }
                .padding(.horizontal, 14)
            }
        }
        .background(Color.signalBg.ignoresSafeArea())
        .task(id: snapshotURL) { await loadSnapshot() }
    }

    private func loadSnapshot() async {
        guard let snapshotURL else { return }
        if let thumbnails {
            snapshotImage = try? await thumbnails.imageAtURL(snapshotURL)
        } else {
            let request = URLRequest(url: snapshotURL, timeoutInterval: 10)
            if let (data, _) = try? await URLSession.shared.data(for: request) {
                snapshotImage = UIImage(data: data)
            }
        }
    }

    // MARK: - Nav bar

    private var navBar: some View {
        HStack(spacing: 9) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.signalFg)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -14) // 44pt hit area, glyph stays near the edge
            Text(event.label)
                .font(.signal(13, .semibold))
                .foregroundStyle(Color.signalFg)
            ScorePill(text: event.scoreText)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    // MARK: - Media

    private var media: some View {
        ZStack {
            if snapshotURL != nil {
                SignalSnapshot(url: snapshotURL, thumbnails: thumbnails)
            } else {
                RadialGradient.signalViewer
            }
            // Solid label-color chip (top-leading).
            Text("\(event.label.uppercased()) \(event.scoreText)")
                .font(.signalMono(9, .bold))
                .foregroundStyle(Color.black.opacity(0.92))
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(event.color, in: RoundedRectangle(cornerRadius: 5))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(7)
            Text(event.durationText)
                .font(.signalMono(9, .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(7)
            if event.hasClip {
                Button { if clipURL != nil { showingClip = true } } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(clipURL == nil)
            }
        }
        .frame(height: 158)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .fullScreenCover(isPresented: $showingClip) {
            if let clipURL {
                SignalClipPlayerView(clipURL: clipURL, onClose: { showingClip = false })
            }
        }
    }

    // MARK: - Meta grid

    private var metaGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
        return LazyVGrid(columns: columns, spacing: 6) {
            metaCell("FACE") {
                if let face = event.recognizedFace {
                    FaceCheck(name: face)
                } else {
                    Text("—").font(.signal(13, .bold)).foregroundStyle(Color.signalFg)
                }
            }
            metaCell("DURATION") {
                Text(event.durationText).font(.signalMono(13, .bold)).foregroundStyle(Color.signalFg)
            }
            metaCell("TOP SCORE") {
                Text(event.scoreText).font(.signalMono(13, .bold)).foregroundStyle(Color.signalFg)
            }
            metaCell("ZONE") { ZonePill(text: event.zone) }
        }
    }

    private func metaCell(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.signalMono(8)).foregroundStyle(Color.signalMutedDim)
            value()
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.signalCard, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.signalHairline, lineWidth: 1))
    }

    // MARK: - Around this time

    private var aroundThisTime: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("AROUND THIS TIME").font(.signalMono(8)).foregroundStyle(Color.signalMutedDim)
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { index in
                        Rectangle()
                            .fill(index.isMultiple(of: 2) ? LinearGradient.signalFilmA : LinearGradient.signalFilmB)
                            .overlay {
                                if index == 2 {
                                    RoundedRectangle(cornerRadius: 2)
                                        .strokeBorder(Color.signalAccent, lineWidth: 2)
                                }
                            }
                    }
                }
                .frame(height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                GeometryReader { geo in
                    let ticks: [(fraction: CGFloat, klass: DetectionClass)] =
                        [(0.14, .vehicle), (0.36, .animal), (0.78, .vehicle)]
                    ForEach(Array(ticks.enumerated()), id: \.offset) { _, tick in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(tick.klass.color)
                            .frame(width: 3, height: 9)
                            .offset(x: geo.size.width * tick.fraction - 1.5, y: -2)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private var actions: some View {
        HStack(spacing: 6) {
            Button(action: onGoLive) {
                HStack(spacing: 6) {
                    GlowDot(color: .black.opacity(0.85), size: 6, glows: false)
                    Text("Go Live").font(.signal(12, .semibold))
                }
                .foregroundStyle(Color.black.opacity(0.9))
                .frame(maxWidth: .infinity).padding(10)
                .background(Color.signalAccent, in: RoundedRectangle(cornerRadius: 8))
            }
            Button(action: onOpenTimeline) {
                Text("Timeline").font(.signal(12, .semibold)).foregroundStyle(Color.signalFg)
                    .frame(maxWidth: .infinity).padding(10)
                    .background(Color.signalCard, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.signalHairline, lineWidth: 1))
            }
            shareButton
            iconAction("trash", tint: .signalDanger, border: Color.signalDanger.opacity(0.3)) {
                confirmingDelete = true
            }
        }
        .buttonStyle(.plain)
        .confirmationDialog("Delete this event?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task { if await onDelete() { onBack() } else { deleteFailed = true } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the event on the server. This can't be undone.")
        }
        .alert("Couldn't delete event", isPresented: $deleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The server rejected the delete. Try again.")
        }
    }

    /// Shares the event snapshot once it's loaded; dimmed until then.
    @ViewBuilder
    private var shareButton: some View {
        if let snapshotImage {
            ShareLink(item: Image(uiImage: snapshotImage),
                      preview: SharePreview(event.label, image: Image(uiImage: snapshotImage))) {
                iconChrome("square.and.arrow.up", tint: .signalFg, border: .signalHairline)
            }
        } else {
            iconChrome("square.and.arrow.up", tint: .signalFg, border: .signalHairline)
                .opacity(0.5)
        }
    }

    private func iconAction(_ systemName: String, tint: Color, border: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { iconChrome(systemName, tint: tint, border: border) }
    }

    private func iconChrome(_ systemName: String, tint: Color, border: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(Color.signalCard, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(border, lineWidth: 1))
    }
}

#Preview("Event Detail · dark") {
    SignalEventDetailScreen(event: MockTimelineData.detailEvent)
        .preferredColorScheme(.dark)
}

#Preview("Event Detail · light") {
    SignalEventDetailScreen(event: MockTimelineData.detailEvent)
        .preferredColorScheme(.light)
}
