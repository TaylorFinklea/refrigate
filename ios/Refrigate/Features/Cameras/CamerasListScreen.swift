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
    private let interceptor: ReloginInterceptor

    init(interceptor: ReloginInterceptor) {
        self.interceptor = interceptor
    }

    func load() async {
        state = .loading
        do {
            let cameras = try await interceptor.execute { client in
                try await client.cameras()
            }
            state = .loaded(cameras)
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}

/// Translates a thrown FrigateError into copy users can act on. Mirrors the
/// pattern in ConnectionViewModel so two screens producing the "we couldn't
/// reach Frigate" outcome don't say it two different ways.
func friendlyMessage(for error: Error) -> String {
    if let frigate = error as? FrigateError {
        switch frigate {
        case .invalidURL: return "Invalid server URL — fix it in Settings."
        case .transport: return "Couldn't reach Frigate. Check your network and the server URL in Settings."
        case .http(let status, _): return "Frigate returned HTTP \(status)."
        case .unauthorized: return "Frigate rejected the saved credentials. Update them in Settings."
        case .notFound: return "Frigate didn't recognize the request."
        case .decoding: return "Frigate returned an unexpected response."
        }
    }
    return error.localizedDescription
}

struct CamerasScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService

    @AppStorage("cameraBrowserLayout") private var layoutRawValue = CameraBrowserLayout.list.rawValue
    @AppStorage("cameraOrder") private var cameraOrderRawValue = CameraOrder.empty.rawValue
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showingReorder = false

    var body: some View {
        content
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingReorder = true
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .disabled(!canReorder)
                    .accessibilityLabel("Reorder cameras")

                    layoutPicker
                }
            }
            .sheet(isPresented: $showingReorder) {
                CameraReorderSheet(cameras: loadedCameras, order: cameraOrderSelection)
            }
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            RefStateView(style: .loading(message: "Loading cameras..."))
        case .loaded(let cameras):
            if cameras.isEmpty {
                RefStateView(style: .empty(
                    title: "No Cameras",
                    message: "Your Frigate server isn't reporting any cameras.",
                    systemImage: "camera"
                ))
            } else {
                cameraBrowser(cameras)
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }

    @ViewBuilder
    private func cameraBrowser(_ cameras: [Camera]) -> some View {
        let orderedCameras = cameraOrder.ordered(cameras)
        GeometryReader { proxy in
            ScrollView {
                if layout.isGrid {
                    cameraGrid(orderedCameras, availableWidth: proxy.size.width)
                } else {
                    cameraList(orderedCameras)
                }
            }
        }
    }

    private func cameraList(_ cameras: [Camera]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.refS) {
            ForEach(cameras) { camera in
                CamerasListRow(camera: camera, service: thumbnails)
                    .padding(.horizontal, Spacing.refL)
                    .padding(.vertical, Spacing.refXS)
            }
        }
        .padding(.vertical, Spacing.refS)
    }

    private func cameraGrid(_ cameras: [Camera], availableWidth: CGFloat) -> some View {
        let columnCount = layout.gridColumnCount(
            horizontalSizeClass: horizontalSizeClass,
            availableWidth: availableWidth
        )
        return VStack(spacing: Spacing.refL) {
            ForEach(cameraGridRows(cameras, columnCount: columnCount)) { row in
                HStack(alignment: .top, spacing: Spacing.refL) {
                    ForEach(row.cameras) { camera in
                        GridTile(camera: camera, service: thumbnails)
                            .frame(maxWidth: .infinity)
                    }
                    ForEach(0..<row.placeholderCount, id: \.self) { _ in
                        Color.clear
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(Spacing.refL)
    }

    private var layout: CameraBrowserLayout {
        CameraBrowserLayout.storedValue(layoutRawValue)
    }

    private var layoutSelection: Binding<CameraBrowserLayout> {
        Binding(
            get: { CameraBrowserLayout.storedValue(layoutRawValue) },
            set: { layoutRawValue = $0.rawValue }
        )
    }

    private var cameraOrder: CameraOrder {
        CameraOrder.storedValue(cameraOrderRawValue)
    }

    private var cameraOrderSelection: Binding<CameraOrder> {
        Binding(
            get: { CameraOrder.storedValue(cameraOrderRawValue) },
            set: { cameraOrderRawValue = $0.rawValue }
        )
    }

    private var loadedCameras: [Camera] {
        if case .loaded(let cameras) = viewModel.state {
            return cameras
        }

        return []
    }

    private var canReorder: Bool {
        loadedCameras.count > 1
    }

    private var layoutPicker: some View {
        Picker("Camera layout", selection: layoutSelection) {
            ForEach(CameraBrowserLayout.allCases) { layout in
                Label(layout.title, systemImage: layout.systemImage)
                    .tag(layout)
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .frame(width: 138)
        .accessibilityLabel("Camera layout")
    }

    private func cameraGridRows(_ cameras: [Camera], columnCount: Int) -> [CameraGridRow] {
        guard columnCount > 0 else { return [] }

        return stride(from: 0, to: cameras.count, by: columnCount).map { startIndex in
            let rowCameras = Array(cameras[startIndex..<min(startIndex + columnCount, cameras.count)])
            return CameraGridRow(
                id: rowCameras.map(\.id).joined(separator: "|"),
                cameras: rowCameras,
                placeholderCount: columnCount - rowCameras.count
            )
        }
    }
}

private struct CameraGridRow: Identifiable {
    let id: String
    let cameras: [Camera]
    let placeholderCount: Int
}
