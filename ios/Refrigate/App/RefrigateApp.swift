import SwiftUI
import SwiftData

@main
struct RefrigateApp: App {
    let modelContainer: ModelContainer = EventStore.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView(modelContainer: modelContainer)
                .modelContainer(modelContainer)
        }
    }
}
