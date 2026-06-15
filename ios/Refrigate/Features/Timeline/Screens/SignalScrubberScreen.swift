import SwiftUI

/// Full-bleed camera player with the filmstrip scrubber. Past playback shows an
/// amber REC pill; degraded (Phase 6 off) collapses to an event-clip player.
struct SignalScrubberScreen: View {
    let camera: String
    let timestamp: String
    let capabilities: ServerCapabilities
    let scrubber: TimeScrubberModel
    let chipEvents: [TimelineEvent]
    var onBack: () -> Void = {}
    var onPlay: () -> Void = {}
    var onPrev: () -> Void = {}
    var onNext: () -> Void = {}
    var onJumpLive: () -> Void = {}

    var body: some View {
        ZStack {
            RadialGradient.signalViewer.ignoresSafeArea()
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                stampPill.padding(.top, 9)
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                Spacer()
                panel
            }
        }
    }

    private var topBar: some View {
        HStack {
            circleButton("chevron.left", action: onBack)
            Spacer()
            Text(camera).font(.signal(14, .semibold)).foregroundStyle(.white)
            Spacer()
            circleButton("ellipsis") {}
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
    }

    private var stampPill: some View {
        HStack(spacing: 6) {
            if capabilities.hasRecordings {
                GlowDot(color: .signalRecording, size: 6, glows: false)
                Text("REC · \(timestamp)").font(.signalMono(10)).foregroundStyle(.signalRecording)
            } else {
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.signalAccent)
                Text("Event clip · \(timestamp)").font(.signalMono(10)).foregroundStyle(Color(red: 0.62, green: 0.78, blue: 0.96))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
    }

    private var panel: some View {
        VStack(spacing: 11) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(chipEvents) { event in
                        LabelChip(detectionClass: event.detectionClass,
                                  text: "\(event.label.uppercased()) \(event.timeText)")
                    }
                }
            }
            if capabilities.hasRecordings {
                TimeScrubber(model: scrubber, height: 38, knobSize: 22)
            } else {
                DegradedScrubberTrack(message: "Continuous recording unavailable — jump between events")
            }
            transport
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 13)
        .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x16 / 255),
                    in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.signalHairline, lineWidth: 1))
        .padding(.horizontal, 9)
        .padding(.bottom, 13)
    }

    private var transport: some View {
        HStack {
            HStack(spacing: 8) {
                Button(action: onPrev) {
                    Image(systemName: "backward.end.fill").font(.system(size: 15))
                        .foregroundStyle(capabilities.hasRecordings ? .white : Color.signalMutedDim)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Button(action: onPlay) {
                    Image(systemName: "pause.fill").font(.system(size: 15)).foregroundStyle(.black)
                        .frame(width: 38, height: 38).background(.white, in: RoundedRectangle(cornerRadius: 11))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Button(action: onNext) {
                    Image(systemName: "forward.end.fill").font(.system(size: 15))
                        .foregroundStyle(capabilities.hasRecordings ? .white : Color.signalMutedDim)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
            }
            Spacer()
            Button(action: onJumpLive) {
                HStack(spacing: 5) {
                    GlowDot(color: .signalLive, size: 6)
                    Text(capabilities.hasRecordings ? "Jump to Live" : "Live")
                        .font(.signal(10, .semibold)).foregroundStyle(.signalLive)
                }
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Color.signalLive.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .buttonStyle(.plain)
    }

    private func circleButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
                .frame(width: 44, height: 44)        // 44pt hit area, 28pt visible chip
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension SignalScrubberScreen {
    static var mockChips: [TimelineEvent] {
        MockTimelineData.entries.compactMap { if case .event(let e) = $0 { e } else { nil } }
    }
}

#Preview("Scrubber · full · dark") {
    SignalScrubberScreen(camera: "Front Door", timestamp: "1:52 PM", capabilities: .full,
                         scrubber: MockTimelineData.playerScrubber, chipEvents: SignalScrubberScreen.mockChips)
        .preferredColorScheme(.dark)
}

#Preview("Scrubber · degraded · dark") {
    SignalScrubberScreen(camera: "Front Door", timestamp: "1:52 PM", capabilities: .degraded,
                         scrubber: MockTimelineData.degradedScrubber, chipEvents: SignalScrubberScreen.mockChips)
        .preferredColorScheme(.dark)
}
