import SwiftUI

struct GridTile: View {
    let camera: Camera
    let service: ThumbnailService
    var onTap: (Camera) -> Void

    var body: some View {
        Button { onTap(camera) } label: {
            VStack(alignment: .leading, spacing: Spacing.refS) {
                RefThumbnail(camera: camera.name, service: service, refreshInterval: 5)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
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
        }
        .buttonStyle(.plain)
    }
}
