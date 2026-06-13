import SwiftUI

struct ConnectionScreen: View {
    @Bindable var viewModel: ConnectionViewModel
    var onConnected: () -> Void = {}
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        NavigationStack {
            Form {
                switch viewModel.step {
                case .url:
                    urlSection
                case .credentials(let mode):
                    credentialsSection(mode: mode)
                case .done:
                    Text("Connected")
                }

                if let error = viewModel.errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            // Cap Form width on iPad — the previous unbounded width pushed
            // the helper copy onto a single 900pt line and left 60% of the
            // screen empty. Two frames: the inner one caps the Form, the
            // outer one centers it in the available width.
            .frame(maxWidth: horizontalSizeClass == .regular ? 640 : .infinity)
            .frame(maxWidth: .infinity)
            .navigationTitle("Add Server")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: viewModel.step) { _, new in
                if new == .done { onConnected() }
            }
        }
    }

    private var urlSection: some View {
        Section {
            TextField("https://frigate.local:5000", text: $viewModel.serverURLText)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                Task { await viewModel.probe() }
            } label: {
                if viewModel.isWorking {
                    ProgressView()
                } else {
                    Text("Connect")
                }
            }
            .disabled(viewModel.isWorking || viewModel.serverURLText.isEmpty)
        } header: {
            Text("Frigate Server")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Use the same URL you'd open in a browser. Connect probes the server for the right auth mode before saving.")
                Text("LAN addresses (an IP, a `.local` name, or a single-word hostname) default to http; other hostnames default to https. Type the scheme explicitly to override. Remote servers need https with a publicly-trusted certificate.")
                Text("Examples:")
                Text("• `192.168.1.42:5000` — LAN by IP")
                Text("• `frigate.local:5000` — LAN by hostname")
                Text("• `https://frigate.example.com` — public reverse proxy")
            }
        }
    }

    private func credentialsSection(mode: FrigateAuthMode) -> some View {
        Section {
            // The URL the credentials are being entered for. Lets the user
            // verify they're typing creds for the right server and gives
            // an at-a-glance hint when the URL was wrong.
            LabeledContent("Server", value: viewModel.serverURLText)
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Username", text: $viewModel.username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $viewModel.password)
                .textContentType(.password)
            Button {
                Task { await viewModel.submitCredentials() }
            } label: {
                if viewModel.isWorking {
                    ProgressView()
                } else {
                    Text("Sign In")
                }
            }
            .disabled(viewModel.isWorking || viewModel.username.isEmpty || viewModel.password.isEmpty)
            Button("Edit Server URL") {
                viewModel.backToURLStep()
            }
            .disabled(viewModel.isWorking)
        } header: {
            Text(mode == .basic ? "Basic Auth" : "Frigate Login")
        } footer: {
            Text(mode == .basic
                 ? "Your reverse proxy requires HTTP basic authentication."
                 : "Use the Frigate username and password from your config.")
        }
    }
}
