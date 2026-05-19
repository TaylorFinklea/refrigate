import SwiftUI

struct RefMetricRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.refBody)
                .foregroundStyle(Color.refForeground)
            Spacer()
            Text(value)
                .font(.refBody)
                .foregroundStyle(Color.refForegroundMuted)
        }
    }
}
