import SwiftUI

struct RefStateView: View {
    enum Style {
        case loading(message: String)
        case empty(title: String, message: String, systemImage: String)
        // `retry`, when non-nil, surfaces a "Try Again" button beneath the
        // description so screens that previously rendered a dead-end error
        // (EventDetailLoader, CamerasList) can offer in-place recovery
        // without forcing the user to back out and re-enter.
        case error(title: String, message: String, retry: (() -> Void)? = nil)
    }

    let style: Style

    var body: some View {
        switch style {
        case .loading(let message):
            VStack(spacing: Spacing.refL) {
                ProgressView()
                Text(message).font(.refBody).foregroundStyle(Color.refForegroundMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .empty(let title, let message, let systemImage):
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(message)
            }

        case .error(let title, let message, let retry):
            ContentUnavailableView {
                Label(title, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.refDanger)
            } description: {
                Text(message)
            } actions: {
                if let retry {
                    Button("Try Again", action: retry)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
