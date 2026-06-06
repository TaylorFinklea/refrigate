import SwiftUI

struct CameraReorderSheet: View {
    let cameras: [Camera]
    @Binding var order: CameraOrder

    @Environment(\.dismiss) private var dismiss

    private var orderedCameras: [Camera] {
        order.ordered(cameras)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(orderedCameras) { camera in
                    Text(camera.displayName)
                }
                .onMove(perform: move)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        order = order.moving(cameras, fromOffsets: source, toOffset: destination)
    }
}
