import SwiftUI

struct SettingsScreen: View {
    let profile: ServerProfile
    var onSignOut: () -> Void
    let session: HTTPSession
    let keychain: KeychainStore
    var onCredentialsUpdated: () -> Void = {}
    @Bindable var notifierSettings: NotifierSettings
    let pushManager: PushManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var activeSheet: SettingsSheet?

    private enum SettingsSheet: String, Identifiable {
        case credentials

        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Host", value: profile.serverURL.host ?? "—")
                LabeledContent("URL", value: profile.serverURL.absoluteString)
                LabeledContent("Auth", value: friendlyAuthMode(profile.authMode))
                if profile.authMode != "none" {
                    Button("Update Credentials") {
                        activeSheet = .credentials
                    }
                }
            }
            notificationsSection
            Section {
                Button("Sign Out", role: .destructive, action: onSignOut)
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            }
        }
        // Cap Form width on iPad (matches ConnectionScreen) so labels and
        // footer text don't stretch across 1000pt of empty real estate.
        .frame(maxWidth: horizontalSizeClass == .regular ? 640 : .infinity)
        .frame(maxWidth: .infinity)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .credentials:
                CredentialEditorSheet(
                    profile: profile,
                    session: session,
                    keychain: keychain,
                    onSaved: onCredentialsUpdated
                )
            }
        }
    }

    /// Maps `ServerProfile.authMode` raw strings to display labels users
    /// recognize. `.capitalized` rendered "Jwt" which means nothing to a
    /// Frigate operator.
    private func friendlyAuthMode(_ raw: String) -> String {
        switch raw {
        case "basic": return "Basic Auth"
        case "jwt": return "Frigate Login"
        case "none": return "None"
        default: return raw.capitalized
        }
    }

    private var notificationsSection: some View {
        Section {
            TextField("Notifier URL", text: $notifierSettings.notifierURLString)
                .textContentType(.URL)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: notifierSettings.notifierURLString) {
                    notifierSettings.persist()
                    pushManager.retryIfPending()
                }
            SecureField("Registration Secret", text: $notifierSettings.registrationSecret)
                .onChange(of: notifierSettings.registrationSecret) {
                    notifierSettings.persist()
                    pushManager.retryIfPending()
                }
            Toggle("Enable Notifications", isOn: notificationsToggle)
            LabeledContent("Status", value: statusText)
            statusAction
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

    /// Contextual recovery action under the status row. `.denied` → jump to
    /// the system Settings (only path to re-grant). `.failed` → retry the
    /// notifier handshake without toggling off and on.
    @ViewBuilder
    private var statusAction: some View {
        switch pushManager.status {
        case .denied:
            Button("Open Settings") { pushManager.openSystemSettings() }
        case .failed:
            Button("Retry Registration") {
                Task { await pushManager.enableNotifications() }
            }
        default:
            EmptyView()
        }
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
