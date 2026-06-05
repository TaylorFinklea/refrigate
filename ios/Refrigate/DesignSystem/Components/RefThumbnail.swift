import SwiftUI

struct RefThumbnail: View {
    let camera: String
    let service: ThumbnailService
    var refreshInterval: TimeInterval = 10
    var contentMode: ContentMode = .fill
    var lastUpdatedAt: Binding<Date?>?

    @State private var image: UIImage?
    @State private var pollTask: Task<Void, Never>?

    init(
        camera: String,
        service: ThumbnailService,
        refreshInterval: TimeInterval = 10,
        contentMode: ContentMode = .fill,
        lastUpdatedAt: Binding<Date?>? = nil
    ) {
        self.camera = camera
        self.service = service
        self.refreshInterval = refreshInterval
        self.contentMode = contentMode
        self.lastUpdatedAt = lastUpdatedAt
    }

    var body: some View {
        ZStack {
            Color.refSurfaceElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .clipped()
            } else {
                Image(systemName: "camera")
                    .font(.title2)
                    .foregroundStyle(Color.refForegroundMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            let key = ThumbnailKey(camera: camera)
            if let first = try? await service.snapshot(for: key) { apply(first) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(refreshInterval))
                if Task.isCancelled { return }
                if let next = try? await service.refreshSnapshot(key) { apply(next) }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func apply(_ snapshot: ThumbnailSnapshot) {
        image = snapshot.image
        lastUpdatedAt?.wrappedValue = snapshot.updatedAt
    }
}
