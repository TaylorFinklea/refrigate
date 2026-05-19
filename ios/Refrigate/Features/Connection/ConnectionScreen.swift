import SwiftUI

struct ConnectionScreen: View {
    @Bindable var viewModel: ConnectionViewModel
    var onConnected: () -> Void = {}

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
            Text("Refrigate connects directly to your Frigate server. Use the same URL you'd open in a browser.")
        }
    }

    private func credentialsSection(mode: FrigateAuthMode) -> some View {
        Section {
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
        } header: {
            Text(mode == .basic ? "Basic Auth" : "Frigate Login")
        } footer: {
            Text(mode == .basic
                 ? "Your reverse proxy requires HTTP basic authentication."
                 : "Use the Frigate username and password from your config.")
        }
    }
}
