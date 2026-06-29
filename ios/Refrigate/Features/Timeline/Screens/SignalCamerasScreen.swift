import SwiftUI

/// The Cameras gallery — Track's squared 2-up tile grid. Tap a tile to open the
/// camera (live + its own timeline).
struct SignalCamerasScreen: View {
    let cameras: [CameraStatus]
    var groups: [CameraGroup] = []
    var onSelect: (CameraStatus) -> Void = { _ in }
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (CameraStatus) -> URL? = { _ in nil }
    /// When provided, the grid offers a "Live" toggle that swaps snapshot tiles for
    /// live WebRTC tiles (each built via this factory). nil → no live wall option.
    var makeLiveViewModel: ((CameraStatus) -> CameraDetailViewModel)? = nil

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Persisted column count for the compact-width (iPhone) grid. Cycles 1→2→3→1.
    @AppStorage("cameraGridColumns") private var gridColumns: Int = 2
    /// Persisted camera order: comma-joined raw camera IDs, e.g. "front_door,driveway".
    @AppStorage("cameraOrder") private var cameraOrder: String = ""
    /// Selected camera-group name ("" = All). A stale name (group removed, or a
    /// different server) falls back to All via `activeGroup`.
    @AppStorage("camerasSelectedGroup") private var selectedGroup: String = ""
    /// Live wall mode — tiles show live WebRTC instead of snapshots. Persisted.
    @AppStorage("camerasLiveWall") private var liveMode: Bool = false

    @State private var showReorder = false

    /// The group currently filtering the grid (nil = All / stale selection).
    private var activeGroup: CameraGroup? { groups.first { $0.name == selectedGroup } }

    private var liveCount: Int { visibleCameras.filter(\.isLive).count }

    /// Cameras sorted by the persisted order. Cameras absent from the saved order
    /// are appended in their original incoming order (handles newly-added cameras).
    private var orderedCameras: [CameraStatus] {
        let ids = cameraOrder.split(separator: ",").map(String.init)
        guard !ids.isEmpty else { return cameras }
        var indexed: [String: Int] = [:]
        for (i, id) in ids.enumerated() { indexed[id] = i }
        return cameras.sorted { a, b in
            let ai = indexed[a.id] ?? Int.max
            let bi = indexed[b.id] ?? Int.max
            if ai == bi { return false } // preserve relative incoming order via stable sort
            return ai < bi
        }
    }

    /// Cameras shown after the selected group filter (All → every camera).
    private var visibleCameras: [CameraStatus] {
        guard let group = activeGroup else { return orderedCameras }
        let allowed = Set(group.cameras)
        return orderedCameras.filter { allowed.contains($0.id) }
    }

    /// iPhone uses the user-selected column count; iPad/regular uses adaptive layout.
    private var columns: [GridItem] {
        if horizontalSizeClass == .regular {
            return [GridItem(.adaptive(minimum: 300), spacing: 12)]
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: gridColumns)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !groups.isEmpty { groupFilterBar }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(visibleCameras) { camera in
                        if liveMode, let makeLiveViewModel {
                            LiveWallTile(status: camera,
                                         makeViewModel: makeLiveViewModel,
                                         snapshotURL: snapshotURL(camera),
                                         thumbnails: thumbnails) { onSelect(camera) }
                        } else {
                            Button { onSelect(camera) } label: {
                                SignalCameraTile(camera: camera,
                                                 snapshotURL: snapshotURL(camera),
                                                 thumbnails: thumbnails)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
            }
        }
        .background(Color.signalBg.ignoresSafeArea())
        .sheet(isPresented: $showReorder) {
            CameraReorderSheet(cameras: orderedCameras, cameraOrder: $cameraOrder)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cameras")
                    .font(.signal(30, .bold))
                    .tracking(-0.6)
                    .foregroundStyle(Color.signalFg)
                Text("\(visibleCameras.count) cameras · \(liveCount) live")
                    .font(.signal(13))
                    .foregroundStyle(Color.signalMuted)
            }
            Spacer()
            HStack(spacing: 8) {
                // Live wall: swap snapshot tiles for live WebRTC tiles.
                if makeLiveViewModel != nil {
                    Button { liveMode.toggle() } label: {
                        Image(systemName: liveMode ? "video.fill" : "video")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(liveMode ? Color.signalAccent : Color.signalMuted)
                            .frame(width: 34, height: 34)
                            .background(toolbarButtonBackground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(liveMode ? "Show snapshots" : "Show live wall")
                }
                // Grid density: cycles 1→2→3→1 on compact width; decorative on iPad.
                Button {
                    if horizontalSizeClass != .regular {
                        gridColumns = gridColumns % 3 + 1
                    }
                } label: {
                    ZStack {
                        toolbarButtonBackground
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.signalMuted)
                        if horizontalSizeClass != .regular {
                            Text("\(gridColumns)")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Color.signalAccent)
                                .offset(x: 9, y: -9)
                        }
                    }
                    .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)

                // Reorder: presents the drag-to-reorder sheet.
                Button { showReorder = true } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.signalMuted)
                        .frame(width: 34, height: 34)
                        .background(Color.signalCard, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 6)
    }

    private var toolbarButtonBackground: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color.signalCard)
    }

    /// Horizontal chips to filter the grid by Frigate camera group — "All" plus
    /// each configured group. Only shown when the server defines groups.
    private var groupFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                groupChip("All", selected: activeGroup == nil) { selectedGroup = "" }
                ForEach(groups) { group in
                    groupChip(group.name, selected: activeGroup?.id == group.id) {
                        selectedGroup = group.name
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)
        }
    }

    private func groupChip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.signal(13, .semibold))
                .foregroundStyle(selected ? Color.black.opacity(0.9) : Color.signalFg.opacity(0.85))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(selected ? Color.signalAccent : Color.signalCard, in: Capsule())
                .overlay(selected ? nil : Capsule().strokeBorder(Color.signalHairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview("Cameras · dark") {
    SignalCamerasScreen(cameras: MockTimelineData.cameras)
        .preferredColorScheme(.dark)
}

#Preview("Cameras · light") {
    SignalCamerasScreen(cameras: MockTimelineData.cameras)
        .preferredColorScheme(.light)
}
