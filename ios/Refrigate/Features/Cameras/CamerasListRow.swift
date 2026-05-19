import SwiftUI

struct CamerasListRow: View {
    let camera: Camera
    let service: ThumbnailService

    var body: some View {
        HStack(spacing: Spacing.refL) {
            RefThumbnail(camera: camera.name, service: service)
                .frame(width: 72, height: 48)

            VStack(alignment: .leading, spacing: Spacing.refXS) {
                HStack(spacing: Spacing.refS) {
                    Text(camera.displayName)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                    if !camera.enabled {
                        RefChip(text: "disabled", tint: .refForegroundMuted)
                    }
                }
                if !camera.trackedObjects.isEmpty {
                    Text(camera.trackedObjects.joined(separator: " · "))
                        .font(.refCaption)
                        .foregroundStyle(Color.refForegroundMuted)
                }
            }

            Spacer()

            if camera.hasAudio {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(Color.refForegroundMuted)
                    .imageScale(.small)
            }
        }
        .padding(.vertical, Spacing.refXS)
    }
}
