import SwiftUI

// Signal-styled filter sheet for the Unified Timeline. Deliberately NOT a system
// Form — the redesign wants a dark Color.signalBg surface with chip + row
// controls that match the rest of the Signal screens. Edits a bound
// TimelineFilter; "Reset" clears it, "Done" dismisses.

struct TimelineFilterSheet: View {
    @Binding var filter: TimelineFilter
    let cameras: [CameraStatus]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    typeSection
                    cameraSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .background(Color.signalBg)
            .navigationTitle("Filter")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset") { filter = TimelineFilter() }
                        .disabled(!filter.isActive)
                        .tint(.signalAccent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .tint(.signalAccent)
                }
            }
        }
    }

    // MARK: - Type

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("TYPE")
            HStack(spacing: 6) {
                typeChip(title: "All", target: nil)
                typeChip(title: "Person", target: .person)
                typeChip(title: "Vehicle", target: .vehicle)
                typeChip(title: "Animal", target: .animal)
            }
        }
    }

    private func typeChip(title: String, target: DetectionClass?) -> some View {
        let selected = filter.detectionClass == target
        return Button {
            filter.detectionClass = target
        } label: {
            Text(title)
                .font(.signal(12, .semibold))
                .foregroundStyle(selected ? Color.black.opacity(0.9) : Color.signalFg)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minHeight: 44)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(selected ? Color.signalAccent : Color.signalCard)
                        .overlay {
                            if !selected {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.signalHairline, lineWidth: 1)
                            }
                        }
                }
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cameras

    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("CAMERAS")
            VStack(spacing: 0) {
                ForEach(Array(cameras.enumerated()), id: \.element.id) { index, camera in
                    cameraRow(camera)
                    if index < cameras.count - 1 {
                        Rectangle()
                            .fill(Color.signalHairline)
                            .frame(height: 1)
                    }
                }
            }
        }
    }

    private func cameraRow(_ camera: CameraStatus) -> some View {
        Button {
            if filter.cameras.contains(camera.displayName) {
                filter.cameras.remove(camera.displayName)
            } else {
                filter.cameras.insert(camera.displayName)
            }
        } label: {
            HStack(spacing: 8) {
                if camera.isLive {
                    GlowDot(color: .signalLive, size: 6)
                }
                Text(camera.displayName)
                    .font(.signal(15))
                    .foregroundStyle(Color.signalFg)
                Spacer()
                if filter.cameras.contains(camera.displayName) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.signalAccent)
                }
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section header

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.signalMono(11))
            .foregroundStyle(Color.signalMutedDim)
    }
}

#Preview {
    StatefulPreviewContainer()
        .preferredColorScheme(.dark)
}

#Preview {
    StatefulPreviewContainer()
        .preferredColorScheme(.light)
}

private struct StatefulPreviewContainer: View {
    @State private var filter = TimelineFilter()

    var body: some View {
        Color.signalBg
            .ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                TimelineFilterSheet(filter: $filter, cameras: MockTimelineData.cameras)
            }
    }
}
