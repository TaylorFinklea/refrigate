import SwiftUI

struct SettingsScreen: View {
    let profile: ServerProfile
    var onSignOut: () -> Void

    var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Host", value: profile.serverURL.host ?? "—")
                LabeledContent("URL", value: profile.serverURL.absoluteString)
                LabeledContent("Auth", value: profile.authMode.capitalized)
            }
            Section {
                Button("Sign Out", role: .destructive, action: onSignOut)
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
