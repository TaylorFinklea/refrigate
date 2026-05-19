import SwiftUI

@MainActor
@Observable
final class CamerasViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([Camera])
        case failed(String)
    }

    var state: State = .idle
    private let client: FrigateClient

    init(client: FrigateClient) {
        self.client = client
    }

    func load() async {
        state = .loading
        do {
            let cameras = try await client.cameras()
            state = .loaded(cameras)
        } catch {
            state = .failed(String(describing: error))
        }
    }
}

struct CamerasListScreen: View {
    @State var viewModel: CamerasViewModel
    var onSignOut: () -> Void = {}

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Cameras")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Sign Out", role: .destructive, action: onSignOut)
                    }
                }
                .task { await viewModel.load() }
                .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView("Loading cameras...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let cameras):
            if cameras.isEmpty {
                ContentUnavailableView("No Cameras", systemImage: "camera", description: Text("Your Frigate server isn't reporting any cameras."))
            } else {
                List(cameras) { camera in
                    HStack {
                        Image(systemName: camera.enabled ? "camera.fill" : "camera")
                            .foregroundStyle(camera.enabled ? .green : .secondary)
                        VStack(alignment: .leading) {
                            Text(camera.name).font(.headline)
                            if !camera.trackedObjects.isEmpty {
                                Text(camera.trackedObjects.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if camera.hasAudio {
                            Image(systemName: "speaker.wave.2.fill")
                                .foregroundStyle(.secondary)
                                .imageScale(.small)
                        }
                    }
                }
            }
        case .failed(let message):
            ContentUnavailableView("Couldn't load cameras", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }
}
