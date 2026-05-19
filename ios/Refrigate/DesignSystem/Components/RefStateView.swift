import SwiftUI

struct RefStateView: View {
    enum Style {
        case loading(message: String)
        case empty(title: String, message: String, systemImage: String)
        case error(title: String, message: String)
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

        case .error(let title, let message):
            ContentUnavailableView {
                Label(title, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.refDanger)
            } description: {
                Text(message)
            }
        }
    }
}
