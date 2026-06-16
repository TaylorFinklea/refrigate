#if DEBUG
import SwiftUI

/// DEBUG-only visual-verification harness. Renders a single redesign screen with
/// mock data, selected by the `-uiScreen <name>` launch argument (+ optional
/// `-uiScheme light`), so screens can be screenshotted in the simulator without
/// a live server. Never reachable in a Release build.
///
/// Launch: `xcrun simctl launch <udid> dev.finklea.refrigate -uiScreen timeline-full`
struct SignalGalleryHost: View {
    let name: String

    var body: some View {
        Group {
            switch name {
            case "timeline-full":
                SignalTimelineScreen(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                                     scrubber: MockTimelineData.timelineScrubber, capabilities: .full,
                                     footageSpans: MockTimelineData.footageSpans,
                                     footageEvents: MockTimelineData.footageEvents,
                                     footageWindow: MockTimelineData.footageWindow)
            case "timeline-degraded":
                SignalTimelineScreen(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                                     scrubber: MockTimelineData.degradedScrubber, capabilities: .degraded)
            case "cameras":
                SignalCamerasScreen(cameras: MockTimelineData.cameras)
            case "detail":
                SignalEventDetailScreen(event: MockTimelineData.detailEvent)
            case "scrubber-full":
                SignalScrubberScreen(camera: "Front Door", timestamp: "1:52 PM", capabilities: .full,
                                     scrubber: MockTimelineData.playerScrubber, chipEvents: galleryChips)
            case "scrubber-degraded":
                SignalScrubberScreen(camera: "Front Door", timestamp: "1:52 PM", capabilities: .degraded,
                                     scrubber: MockTimelineData.degradedScrubber, chipEvents: galleryChips)
            case "ipad-full":
                SignalLargeLayout(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                                  scrubber: MockTimelineData.viewerScrubber, capabilities: .full,
                                  footageSpans: MockTimelineData.footageSpans,
                                  footageEvents: MockTimelineData.footageEvents,
                                  footageWindow: MockTimelineData.footageWindow)
            case "ipad-degraded":
                SignalLargeLayout(entries: MockTimelineData.entries, cameras: MockTimelineData.cameras,
                                  scrubber: MockTimelineData.degradedScrubber, capabilities: .degraded)
            case "settings":
                NavigationStack {
                    SignalSettingsScreen(
                        profile: ServerProfile(serverURL: URL(string: "https://frig.finklea.ninja")!,
                                               displayName: "Home", authMode: "jwt"),
                        onSignOut: {},
                        session: URLSession.shared,
                        keychain: KeychainStore(),
                        notifierSettings: NotifierSettings.shared,
                        pushManager: PushManager.shared
                    )
                }
            case "filter-sheet":
                GalleryFilterSheet()
            case "skeleton":
                ZStack {
                    Color.signalBg.ignoresSafeArea()
                    SignalSkeletonRows().frame(maxHeight: .infinity, alignment: .top).padding(.top, 40)
                }
            default:
                Text("Unknown gallery screen: \(name)").foregroundStyle(Color.signalFg)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.signalBg)
            }
        }
        .preferredColorScheme(SignalGalleryHost.scheme)
    }

    private var galleryChips: [TimelineEvent] {
        MockTimelineData.entries.compactMap { if case .event(let e) = $0 { e } else { nil } }
    }

    /// `-uiScreen <name>` launch argument, or nil (→ run the real app).
    static var requestedScreen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-uiScreen"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    /// `-uiScheme light` forces light; default dark (design primary).
    static var scheme: ColorScheme {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-uiScheme"), index + 1 < args.count, args[index + 1] == "light" {
            return .light
        }
        return .dark
    }
}

/// Stateful wrapper so the filter sheet has a live binding (pre-set to Person).
private struct GalleryFilterSheet: View {
    @State private var filter = TimelineFilter(detectionClass: .person, cameras: ["Driveway"])
    var body: some View {
        TimelineFilterSheet(filter: $filter, cameras: MockTimelineData.cameras)
    }
}
#endif
