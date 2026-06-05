import SwiftUI

struct CamerasListRow: View {
    let camera: Camera
    let service: ThumbnailService

    @State private var thumbnailUpdatedAt: Date?

    var body: some View {
        HStack(spacing: Spacing.refL) {
            thumbnail

            NavigationLink(value: camera) {
                metadata
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, Spacing.refXS)
    }

    private var thumbnail: some View {
        RefThumbnail(camera: camera.name, service: service, lastUpdatedAt: $thumbnailUpdatedAt)
            .frame(width: 72, height: 48)
            .overlay(alignment: .bottomTrailing) {
                ThumbnailUpdateBadge(updatedAt: thumbnailUpdatedAt)
                    .padding(4)
            }
    }

    private var metadata: some View {
        HStack(spacing: Spacing.refL) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
