import SwiftUI

/// The Cameras gallery — Track's squared 2-up tile grid. Tap a tile to open the
/// camera (live + its own timeline).
struct SignalCamerasScreen: View {
    let cameras: [CameraStatus]
    var onSelect: (CameraStatus) -> Void = { _ in }
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (CameraStatus) -> URL? = { _ in nil }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Persisted column count for the compact-width (iPhone) grid. Cycles 1→2→3→1.
    @AppStorage("cameraGridColumns") private var gridColumns: Int = 2
    /// Persisted camera order: comma-joined raw camera IDs, e.g. "front_door,driveway".
    @AppStorage("cameraOrder") private var cameraOrder: String = ""

    @State private var showReorder = false

    private var liveCount: Int { cameras.filter(\.isLive).count }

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
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(orderedCameras) { camera in
                        Button { onSelect(camera) } label: {
                            SignalCameraTile(camera: camera,
                                             snapshotURL: snapshotURL(camera),
                                             thumbnails: thumbnails)
                        }
                        .buttonStyle(.plain)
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
                Text("\(cameras.count) cameras · \(liveCount) live")
                    .font(.signal(13))
                    .foregroundStyle(Color.signalMuted)
            }
            Spacer()
            HStack(spacing: 8) {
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
}

#Preview("Cameras · dark") {
    SignalCamerasScreen(cameras: MockTimelineData.cameras)
        .preferredColorScheme(.dark)
}

#Preview("Cameras · light") {
    SignalCamerasScreen(cameras: MockTimelineData.cameras)
        .preferredColorScheme(.light)
}
