import SwiftUI

/// The Cameras gallery — Track's squared 2-up tile grid. Tap a tile to open the
/// camera (live + its own timeline).
struct SignalCamerasScreen: View {
    let cameras: [CameraStatus]
    var onSelect: (CameraStatus) -> Void = { _ in }
    var thumbnails: ThumbnailService? = nil
    var snapshotURL: (CameraStatus) -> URL? = { _ in nil }

    private var liveCount: Int { cameras.filter(\.isLive).count }
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(cameras) { camera in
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
                toolbarButton("square.grid.2x2")
                toolbarButton("arrow.up.arrow.down")
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 6)
    }

    private func toolbarButton(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color.signalMuted)
            .frame(width: 34, height: 34)
            .background(Color.signalCard, in: RoundedRectangle(cornerRadius: 10))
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
