import AVFoundation
import SwiftUI

/// Full-screen recorded-footage player: the `/vod` HLS video with the Signal
/// filmstrip scrubber driving seek. Reached by "Open in Timeline" from an event.
struct SignalRecordedScrubberScreen: View {
    @State private var player: RecordedPlayer
    let baseScrubber: TimeScrubberModel
    let cameraName: String
    let stampText: String
    var onClose: () -> Void = {}

    @State private var scrubFraction: Double
    @State private var didInitialSeek = false
    @State private var isDragging = false

    init(player: RecordedPlayer, scrubber: TimeScrubberModel, cameraName: String,
         stampText: String, startFraction: Double, onClose: @escaping () -> Void = {}) {
        _player = State(initialValue: player)
        self.baseScrubber = scrubber
        self.cameraName = cameraName
        self.stampText = stampText
        self.onClose = onClose
        _scrubFraction = State(initialValue: min(max(startFraction, 0), 1))
    }

    /// The scrubber model with the live playhead position overlaid.
    private var model: TimeScrubberModel {
        var m = baseScrubber
        m.playheadFraction = scrubFraction
        m.playheadIsLive = scrubFraction >= 0.999
        return m
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RecordedPlayerLayer(player: player.player).ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.6)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                Spacer()
                if case .failed(let message) = player.state { failure(message) }
                bottomPanel
            }
        }
        // Start at the focus time (the event's position in the day) once the
        // stream is ready — the player auto-starts at the window start otherwise.
        .onChange(of: player.state) { _, newState in
            if newState == .playing, !didInitialSeek {
                didInitialSeek = true
                player.seek(toFraction: scrubFraction)
            }
        }
        // Advance the playhead during playback, but never fight an active drag.
        .onChange(of: player.currentFraction) { _, fraction in
            guard didInitialSeek, !isDragging else { return }
            scrubFraction = fraction
        }
        .onDisappear { player.stop() }
    }

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "chevron.left").font(.signal(15, .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            Spacer()
            Text(cameraName).font(.signal(14, .semibold)).foregroundStyle(.white)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 6).padding(.top, 2)
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                GlowDot(color: .signalRecording, size: 6, glows: false)
                Text("REC · \(stampText)").font(.signalMono(10)).foregroundStyle(.signalRecording)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .offset(y: 30)
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: Spacing.refS) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 24)).foregroundStyle(.signalDanger)
            Text("Couldn't play recording").font(.signal(14, .semibold)).foregroundStyle(.white)
            Text(message).font(.signal(11)).foregroundStyle(.signalMuted).multilineTextAlignment(.center)
        }
        .padding(Spacing.refL)
    }

    private var bottomPanel: some View {
        VStack(spacing: 12) {
            // Draggable scrub over the filmstrip — TimeScrubber's own gesture
            // drives the live seek (wrapping it externally would shadow that one).
            TimeScrubber(model: model, height: 40, knobSize: 24,
                         onSeek: { fraction, isFinal in
                             isDragging = !isFinal
                             scrubFraction = fraction
                             player.seek(toFraction: fraction)
                         })
                .frame(height: 62)

            HStack {
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.state == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 16)).foregroundStyle(.black)
                        .frame(width: 40, height: 40).background(.white, in: RoundedRectangle(cornerRadius: 11))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Spacer()
                Button {
                    scrubFraction = 1
                    player.seek(toFraction: 1)
                } label: {
                    HStack(spacing: 5) {
                        GlowDot(color: .signalLive, size: 6)
                        Text("Latest").font(.signal(11, .semibold)).foregroundStyle(.signalLive)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.signalLive.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 16)
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.4))
    }
}

/// Bare AVPlayerLayer host (no default controls — the Signal scrubber is the UI).
private struct RecordedPlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> UIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Loads a camera's recordings + drives the recorded scrubber. Presented from
/// "Open in Timeline" on an event.
struct SignalRecordedScrubberContainer: View {
    let cameraID: String
    let displayName: String
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let focusTime: Date
    var onClose: () -> Void = {}

    @State private var player: RecordedPlayer?
    @State private var scrubber: TimeScrubberModel = MockTimelineData.degradedScrubber
    @State private var phase: Phase = .loading

    enum Phase: Equatable { case loading, ready, empty, failed(String) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .ready:
                if let player {
                    SignalRecordedScrubberScreen(
                        player: player, scrubber: scrubber, cameraName: displayName,
                        stampText: focusTime.formatted(.dateTime.hour().minute()),
                        startFraction: startFraction, onClose: onClose)
                }
            case .loading:
                ProgressView().controlSize(.large).tint(Color.signalAccent)
            case .empty:
                message("No recordings", "This camera has no continuous footage for today.")
            case .failed(let m):
                message("Couldn't load recordings", m)
            }
        }
        .task { await load() }
        // The container owns construction, so it owns teardown — can't be skipped
        // if the screen's onDisappear doesn't fire. stop() is idempotent.
        .onDisappear { player?.stop() }
    }

    private var dayStart: Date { Calendar.current.startOfDay(for: Date()) }

    private var startFraction: Double {
        let total = max(1, Date().timeIntervalSince(dayStart))
        return min(max(focusTime.timeIntervalSince(dayStart) / total, 0), 1)
    }

    private func load() async {
        let now = Date()
        do {
            let recordings = try await interceptor.execute {
                try await $0.recordings(camera: cameraID, after: dayStart, before: now)
            }
            // The view may have been dismissed during the fetch; bail before
            // constructing a player nothing would own to tear down.
            try Task.checkCancellation()
            guard !recordings.isEmpty else { phase = .empty; return }
            scrubber = FootageScrubberBuilder.scrubber(
                recordings: recordings, events: [], windowStart: dayStart, windowEnd: now, now: now)
            let vodURL = client.recordingVODURL(camera: cameraID, start: dayStart, end: now)
            player = RecordedPlayer(vodURL: vodURL, windowStart: dayStart, windowEnd: now)
            phase = .ready
        } catch is CancellationError {
            // View went away mid-load — nothing to present, nothing to clean up.
        } catch {
            phase = .failed(friendlyMessage(for: error))
        }
    }

    private func message(_ title: String, _ body: String) -> some View {
        VStack(spacing: Spacing.refS) {
            Text(title).font(.signal(16, .semibold)).foregroundStyle(.white)
            Text(body).font(.signal(12)).foregroundStyle(.signalMuted).multilineTextAlignment(.center)
            Button("Close", action: onClose).foregroundStyle(.signalAccent).padding(.top, Spacing.refS)
        }
        .padding(Spacing.refXL)
    }
}
