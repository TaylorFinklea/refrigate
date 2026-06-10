import SwiftUI
import SwiftData

@main
struct RefrigateApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    let modelContainer: ModelContainer = EventStore.makeContainer()

    init() {
        AppAudioSessionConfigurator.prepareForLiveAudioIfPossible()
    }

    var body: some Scene {
        WindowGroup {
            RootView(modelContainer: modelContainer)
                .modelContainer(modelContainer)
        }
    }
}
