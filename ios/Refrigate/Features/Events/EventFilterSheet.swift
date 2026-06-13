import SwiftUI

struct EventFilterSheet: View {
    @Binding var filter: EventFilter
    let availableCameras: [String]
    let availableLabels: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Time Range") {
                    Picker("Range", selection: $filter.range) {
                        ForEach(TimeRange.allCases) { range in
                            Text(range.label).tag(range)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Cameras") {
                    if availableCameras.isEmpty {
                        Text("No cameras").foregroundStyle(Color.refForegroundMuted)
                    }
                    ForEach(availableCameras, id: \.self) { camera in
                        toggleRow(title: camera, set: $filter.cameras, value: camera)
                    }
                }

                Section("Objects") {
                    if availableLabels.isEmpty {
                        Text("No objects").foregroundStyle(Color.refForegroundMuted)
                    }
                    ForEach(availableLabels, id: \.self) { label in
                        toggleRow(title: label.capitalized, set: $filter.labels, value: label)
                    }
                }
            }
            .navigationTitle("Filter Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { filter = EventFilter() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func toggleRow(title: String, set: Binding<Set<String>>, value: String) -> some View {
        Button {
            if set.wrappedValue.contains(value) {
                set.wrappedValue.remove(value)
            } else {
                set.wrappedValue.insert(value)
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.refForeground)
                Spacer()
                if set.wrappedValue.contains(value) {
                    Image(systemName: "checkmark").foregroundStyle(Color.refAccent)
                }
            }
        }
    }
}
