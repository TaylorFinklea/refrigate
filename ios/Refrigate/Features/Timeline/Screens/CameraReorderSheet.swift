import SwiftUI

/// A drag-to-reorder sheet for the iPhone Cameras grid. Presented from
/// `SignalCamerasScreen` when the user taps the ⇅ toolbar button.
///
/// Writes the new order back into `cameraOrder` (an `@AppStorage` binding of
/// comma-joined camera IDs) so `SignalCamerasScreen` re-sorts on dismiss.
struct CameraReorderSheet: View {
    /// The cameras already sorted by the current saved order (passed in from the
    /// screen so we start from the live display order, not original server order).
    let cameras: [CameraStatus]

    /// Binding into `@AppStorage("cameraOrder")` in the parent screen.
    @Binding var cameraOrder: String

    @Environment(\.dismiss) private var dismiss

    /// Local mutable list driven by `.onMove`.
    @State private var items: [CameraStatus]

    init(cameras: [CameraStatus], cameraOrder: Binding<String>) {
        self.cameras = cameras
        self._cameraOrder = cameraOrder
        self._items = State(initialValue: cameras)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { camera in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(camera.detectionColor.opacity(0.25))
                            .frame(width: 6, height: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(camera.displayName)
                                .font(.signal(15, .semibold))
                                .foregroundStyle(Color.signalFg)
                            Text(camera.detectionText)
                                .font(.signal(11))
                                .foregroundStyle(Color.signalMuted)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onMove(perform: move)
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .background(Color.signalBg.ignoresSafeArea())
            .navigationTitle("Reorder Cameras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        commitOrder()
                        dismiss()
                    }
                    .font(.signal(15, .semibold))
                }
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
        // Persist on every move so a swipe-to-dismiss doesn't lose the reorder.
        commitOrder()
    }

    private func commitOrder() {
        cameraOrder = items.map(\.id).joined(separator: ",")
    }
}

#Preview {
    CameraReorderSheet(
        cameras: MockTimelineData.cameras,
        cameraOrder: .constant("")
    )
    .preferredColorScheme(.dark)
}
