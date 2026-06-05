import SwiftUI

struct CredentialEditorSheet: View {
    @State private var viewModel: CredentialEditorViewModel
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    init(
        profile: ServerProfile,
        session: HTTPSession,
        keychain: KeychainStore,
        onSaved: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: CredentialEditorViewModel(
            profile: profile,
            session: session,
            keychain: keychain
        ))
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Username", text: $viewModel.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $viewModel.password)
                        .textContentType(.password)
                } footer: {
                    Text("Credentials are verified with Frigate before replacing the saved keychain entry.")
                }

                if let error = viewModel.errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Update Credentials")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            if await viewModel.save() {
                                onSaved()
                                dismiss()
                            }
                        }
                    } label: {
                        if viewModel.isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!viewModel.canSave)
                }
            }
        }
    }
}
