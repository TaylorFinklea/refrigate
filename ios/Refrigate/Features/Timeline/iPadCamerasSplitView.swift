import SwiftUI

/// iPad/regular-width variant of the Cameras tab: a `NavigationSplitView`
/// sidebar listing all cameras; tapping one opens its live `CameraDetailScreen`
/// in the detail pane. Deep-link handling mirrors `SignalCamerasContainer`.
@MainActor
struct iPadCamerasSplitView: View {
    // Owned via @State so the loaded camera state survives RootView re-renders
    // (the parent must not recreate it each render — that would blank the list).
    @State private var dataSource: CamerasDataSource
    let client: FrigateClient
    @Binding var deepLinkCameraName: String?

    @State private var selectedCamera: Camera?
    /// Group filter — shares the iPhone grid's persisted selection key.
    @AppStorage("camerasSelectedGroup") private var selectedGroup: String = ""

    /// The group currently filtering the sidebar (nil = All / stale selection).
    private var activeGroup: CameraGroup? { dataSource.groups.first { $0.name == selectedGroup } }

    /// Sidebar cameras after the selected group filter (All → every camera).
    private var visibleStatuses: [CameraStatus] {
        guard let group = activeGroup else { return dataSource.statuses }
        let allowed = Set(group.cameras)
        return dataSource.statuses.filter { allowed.contains($0.id) }
    }

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService,
         deepLinkCameraName: Binding<String?>, cacheKey: String = "") {
        self.client = client
        _dataSource = State(initialValue: CamerasDataSource(
            interceptor: interceptor, client: client, thumbnails: thumbnails, cacheKey: cacheKey))
        _deepLinkCameraName = deepLinkCameraName
    }

    var body: some View {
        NavigationSplitView {
            List(visibleStatuses, selection: $selectedCamera) { status in
                cameraRow(status)
                    .tag(dataSource.select(status))
            }
            .listStyle(.sidebar)
            .navigationTitle("Cameras")
            .toolbar {
                // Group filter — only when the server defines camera groups.
                if !dataSource.groups.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker("Group", selection: $selectedGroup) {
                                Text("All").tag("")
                                ForEach(dataSource.groups) { group in
                                    Text(group.name).tag(group.name)
                                }
                            }
                        } label: {
                            Label(activeGroup?.name ?? "All",
                                  systemImage: "line.3.horizontal.decrease.circle")
                        }
                    }
                }
            }
            .overlay {
                switch dataSource.state {
                case .loading where dataSource.statuses.isEmpty:
                    ProgressView().controlSize(.large).tint(Color.signalAccent)
                case .failed(let message) where dataSource.statuses.isEmpty:
                    ContentUnavailableView {
                        Label("Couldn't load cameras", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    }
                    .foregroundStyle(Color.signalFg)
                default:
                    EmptyView()
                }
            }
        } detail: {
            if let camera = selectedCamera {
                CameraDetailScreen(
                    viewModel: dataSource.detailViewModel(for: camera),
                    thumbnails: dataSource.thumbnails,
                    client: client,
                    interceptor: dataSource.interceptor
                )
                .id(camera.id)
            } else {
                ContentUnavailableView("Select a camera", systemImage: "video")
            }
        }
        .task { await dataSource.load() }
        .task(id: deepLinkCameraName) {
            guard let name = deepLinkCameraName else { return }
            selectedCamera = Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)
            deepLinkCameraName = nil
        }
    }

    @ViewBuilder
    private func cameraRow(_ status: CameraStatus) -> some View {
        HStack(spacing: 10) {
            SignalSnapshot(
                url: dataSource.snapshotURL(for: status),
                thumbnails: dataSource.thumbnails,
                refreshInterval: status.isLive ? 5 : nil,
                maxHeight: 240
            )
            .frame(width: 72, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.signalHairline, lineWidth: 1)
            )
            .overlay(alignment: .topLeading) {
                if status.isLive || status.isRecording {
                    GlowDot(
                        color: status.isLive ? .signalLive : .signalRecording,
                        size: 5
                    )
                    .padding(4)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(status.displayName)
                    .font(.signal(14, .semibold))
                    .foregroundStyle(Color.signalFg)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(status.detectionColor)
                        .frame(width: 5, height: 5)
                    Text(status.detectionText)
                        .font(.signal(11))
                        .foregroundStyle(Color.signalMuted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
