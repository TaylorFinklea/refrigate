import SwiftUI

struct SettingsScreen: View {
    let profile: ServerProfile
    var onSignOut: () -> Void
    @Bindable var notifierSettings: NotifierSettings
    let pushManager: PushManager

    var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Host", value: profile.serverURL.host ?? "—")
                LabeledContent("URL", value: profile.serverURL.absoluteString)
                LabeledContent("Auth", value: profile.authMode.capitalized)
            }
            notificationsSection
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

    private var notificationsSection: some View {
        Section {
            TextField("Notifier URL", text: $notifierSettings.notifierURLString)
                .textContentType(.URL)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: notifierSettings.notifierURLString) { notifierSettings.persist() }
            SecureField("Registration Secret", text: $notifierSettings.registrationSecret)
                .onChange(of: notifierSettings.registrationSecret) { notifierSettings.persist() }
            Toggle("Enable Notifications", isOn: notificationsToggle)
            LabeledContent("Status", value: statusText)
        } header: {
            Text("Notifications")
        } footer: {
            Text("Refrigate's notifier service relays Frigate alerts to this device as push notifications. Enter its URL and registration secret, then enable notifications.")
        }
    }

    /// Drives the Enable toggle: flipping it on requests authorization and
    /// registers the device; flipping it off deregisters it.
    private var notificationsToggle: Binding<Bool> {
        Binding(
            get: { notifierSettings.notificationsEnabled },
            set: { isOn in
                if isOn {
                    Task { await pushManager.enableNotifications() }
                } else {
                    Task { await pushManager.deregister() }
                }
            }
        )
    }

    private var statusText: String {
        switch pushManager.status {
        case .disabled: return "Off"
        case .requesting: return "Registering…"
        case .registered: return "Registered"
        case .denied: return "Permission denied"
        case .failed(let message): return message
        }
    }
}
