import SwiftUI

@main
struct RefrigateApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        AppAudioSessionConfigurator.prepareForLiveAudioIfPossible()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = SignalGalleryHost.requestedScreen {
                SignalGalleryHost(name: screen) // DEBUG visual-verification harness
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            // App-wide accent so system controls (switches, pickers, the
            // sidebar selection) match the design system instead of the
            // default system blue.
            .tint(Color.refAccent)
    }
}
