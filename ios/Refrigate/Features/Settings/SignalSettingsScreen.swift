import SwiftUI

/// Settings reskinned to the Signal language: a dark, custom-headed list over
/// `signalBg` with elevated rows. Drop-in for `SettingsScreen` — same inputs and
/// the same wired actions (credential sheet, notifier fields, enable toggle,
/// status recovery, sign out). Settings wasn't in the design mockups, so this
/// matches the redesign's tokens rather than a pixel spec.
struct SignalSettingsScreen: View {
    let profile: ServerProfile
    var onSignOut: () -> Void
    let session: HTTPSession
    let keychain: KeychainStore
    var onCredentialsUpdated: () -> Void = {}
    @Bindable var notifierSettings: NotifierSettings
    let pushManager: PushManager

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var activeSheet: SettingsSheet?
    /// Default span (seconds) the bottom timeline opens at; read by the scrubber.
    @AppStorage("timelineDefaultWindowSeconds") private var timelineWindow: Double = 7200
    @AppStorage(FeatureFlags.coldStartCacheKey) private var coldStartCache = false

    private enum SettingsSheet: String, Identifiable {
        case credentials
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Settings")
                .font(.signal(30, .bold))
                .tracking(-0.6)
                .foregroundStyle(Color.signalFg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.top, 6)
                .padding(.bottom, 8)

            List {
                serverSection
                timelineSection
                experimentalSection
                notificationsSection
                Section {
                    Button("Sign Out", role: .destructive, action: onSignOut)
                        .foregroundStyle(Color.signalDanger)
                }
                .listRowBackground(Color.signalElevated)
                Section {
                    infoRow("Version", appVersion, mono: true)
                } header: {
                    sectionHeader("About")
                }
                .listRowBackground(Color.signalElevated)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .tint(Color.signalAccent)
            // Cap width on iPad so rows don't stretch across the full pane.
            .frame(maxWidth: horizontalSizeClass == .regular ? 640 : .infinity)
        }
        .frame(maxWidth: .infinity)
        .background(Color.signalBg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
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

    // MARK: - Server

    private var serverSection: some View {
        Section {
            infoRow("Host", profile.serverURL.host ?? "—", mono: true)
            infoRow("URL", profile.serverURL.absoluteString, mono: true)
            infoRow("Auth", friendlyAuthMode(profile.authMode))
            if profile.authMode != "none" {
                Button("Update Credentials") { activeSheet = .credentials }
                    .foregroundStyle(Color.signalAccent)
            }
        } header: {
            sectionHeader("Server")
        }
        .listRowBackground(Color.signalElevated)
    }

    // MARK: - Timeline

    private var timelineSection: some View {
        Section {
            Picker("Default zoom", selection: $timelineWindow) {
                Text("1 hour").tag(3600.0)
                Text("2 hours").tag(7200.0)
                Text("4 hours").tag(14400.0)
                Text("6 hours").tag(21600.0)
                Text("12 hours").tag(43200.0)
                Text("Full day").tag(86400.0)
            }
            .foregroundStyle(Color.signalFg)
        } header: {
            sectionHeader("Timeline")
        } footer: {
            Text("The bottom timeline opens at this window. Pinch, drag, or the chips change it on the fly.")
                .font(.signal(12))
                .foregroundStyle(Color.signalMutedDim)
        }
        .listRowBackground(Color.signalElevated)
    }

    // MARK: - Experimental

    private var experimentalSection: some View {
        Section {
            Toggle("Cache thumbnails on launch", isOn: $coldStartCache)
                .foregroundStyle(Color.signalFg)
        } header: {
            sectionHeader("Experimental")
        } footer: {
            Text("Show the last-seen cameras and thumbnails instantly on a cold start (from an on-disk cache), then refresh them in place. Off restores today's live-loading behavior.")
                .font(.signal(12))
                .foregroundStyle(Color.signalMutedDim)
        }
        .listRowBackground(Color.signalElevated)
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        Section {
            TextField("Notifier URL", text: $notifierSettings.notifierURLString)
                .textContentType(.URL)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .foregroundStyle(Color.signalFg)
                .onChange(of: notifierSettings.notifierURLString) {
                    notifierSettings.persist()
                    pushManager.retryIfPending()
                }
            SecureField("Registration Secret", text: $notifierSettings.registrationSecret)
                .foregroundStyle(Color.signalFg)
                .onChange(of: notifierSettings.registrationSecret) {
                    notifierSettings.persist()
                    pushManager.retryIfPending()
                }
            Toggle("Enable Notifications", isOn: notificationsToggle)
                .foregroundStyle(Color.signalFg)
            infoRow("Status", statusText)
            statusAction
        } header: {
            sectionHeader("Notifications")
        } footer: {
            Text("Refrigate's notifier service relays Frigate alerts to this device as push notifications. Enter its URL and registration secret, then enable notifications.")
                .font(.signal(12))
                .foregroundStyle(Color.signalMutedDim)
        }
        .listRowBackground(Color.signalElevated)
    }

    /// Flipping on requests authorization + registers; off deregisters.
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

    /// `.denied` → system Settings; `.failed` → retry the handshake.
    @ViewBuilder
    private var statusAction: some View {
        switch pushManager.status {
        case .denied:
            Button("Open Settings") { pushManager.openSystemSettings() }
                .foregroundStyle(Color.signalAccent)
        case .failed:
            Button("Retry Registration") {
                Task { await pushManager.enableNotifications() }
            }
            .foregroundStyle(Color.signalAccent)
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

    // MARK: - Helpers

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private func friendlyAuthMode(_ raw: String) -> String {
        switch raw {
        case "basic": return "Basic Auth"
        case "jwt": return "Frigate Login"
        case "none": return "None"
        default: return raw.capitalized
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.signalMono(11, .semibold))
            .foregroundStyle(Color.signalMutedDim)
            .textCase(nil)
    }

    private func infoRow(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.signalFg)
            Spacer(minLength: 12)
            Text(value)
                .font(mono ? .signalMono(13) : .signal(15))
                .foregroundStyle(Color.signalMuted)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

#Preview("Settings · dark") {
    NavigationStack {
        SignalSettingsScreen(
            profile: ServerProfile(serverURL: URL(string: "https://frig.example.com")!,
                                   displayName: "Home", authMode: "jwt"),
            onSignOut: {},
            session: URLSession.shared,
            keychain: KeychainStore(),
            notifierSettings: NotifierSettings.shared,
            pushManager: PushManager.shared
        )
    }
    .preferredColorScheme(.dark)
}
