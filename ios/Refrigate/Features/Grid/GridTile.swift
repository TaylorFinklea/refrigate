import SwiftUI

struct GridTile: View {
    let camera: Camera
    let service: ThumbnailService

    @State private var thumbnailUpdatedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.refS) {
            ZStack(alignment: .bottomTrailing) {
                NavigationLink(value: camera) {
                    RefThumbnail(
                        camera: camera.name,
                        service: service,
                        refreshInterval: 5,
                        lastUpdatedAt: $thumbnailUpdatedAt
                    )
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                }
                .buttonStyle(.plain)

                ThumbnailUpdateBadge(updatedAt: thumbnailUpdatedAt)
                    .padding(Spacing.refS)
            }

            NavigationLink(value: camera) {
                HStack {
                    Text(camera.displayName)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                        .lineLimit(1)
                    Spacer()
                    if camera.hasAudio {
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(Color.refForegroundMuted)
                            .imageScale(.small)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}
