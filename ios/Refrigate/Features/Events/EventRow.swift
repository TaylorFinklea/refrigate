import SwiftUI

struct EventRow: View {
    let event: CachedEvent
    let snapshotURL: URL
    let thumbnails: ThumbnailService

    var body: some View {
        HStack(spacing: Spacing.refL) {
            EventThumbnail(url: snapshotURL, thumbnails: thumbnails)
                .frame(width: 88, height: 56)

            VStack(alignment: .leading, spacing: Spacing.refXS) {
                HStack(spacing: Spacing.refS) {
                    Text(event.displayLabel)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                    if let subLabel = event.subLabel {
                        RefChip(text: subLabel)
                    }
                }
                Text(event.camera)
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
                Text(event.startTime, format: .dateTime.hour().minute().second())
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
            }

            Spacer()

            if event.hasClip {
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(Color.refAccent)
            }
        }
        .padding(.vertical, Spacing.refXS)
    }
}

/// Event snapshots are static (the event already happened) so this is a
/// one-shot async image load, not a polling thumbnail.
private struct EventThumbnail: View {
    let url: URL
    let thumbnails: ThumbnailService
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.refSurfaceElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipped()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(Color.refForegroundMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task {
            image = try? await thumbnails.imageAtURL(url)
        }
    }
}
