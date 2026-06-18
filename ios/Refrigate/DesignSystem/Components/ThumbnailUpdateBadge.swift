import SwiftUI

enum ThumbnailTimestampFormatter {
    static func compactText(for updatedAt: Date, now: Date) -> String {
        let elapsedSeconds = max(0, Int(now.timeIntervalSince(updatedAt)))
        if elapsedSeconds < 60 {
            return "\(elapsedSeconds)s"
        }

        let minutes = elapsedSeconds / 60
        if minutes < 60 {
            return "\(minutes)m"
        }

        if elapsedSeconds <= 86_400 {
            return "\(elapsedSeconds / 3_600)h"
        }

        return "Long ago"
    }

    static func exactText(for updatedAt: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(updatedAt, inSameDayAs: now) {
            return "Updated \(updatedAt.formatted(date: .omitted, time: .shortened))"
        }

        return "Updated \(updatedAt.formatted(date: .abbreviated, time: .shortened))"
    }
}

struct ThumbnailUpdateBadge: View {
    let updatedAt: Date?
    /// Interactive (detail surface): tap to toggle the exact time. Non-interactive
    /// (grid card): a compact ticking age chip with no Button — safe to nest inside
    /// the tappable camera tile.
    var interactive: Bool = true

    @State private var showsExactTime = false

    var body: some View {
        if let updatedAt {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                content(for: updatedAt, now: timeline.date)
            }
        }
    }

    @ViewBuilder
    private func content(for updatedAt: Date, now: Date) -> some View {
        if interactive {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showsExactTime.toggle()
                }
            } label: {
                chip(text: labelText(for: updatedAt, now: now))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thumbnail last updated")
            .accessibilityValue(ThumbnailTimestampFormatter.exactText(for: updatedAt, now: now))
        } else {
            chip(text: ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now))
                .accessibilityLabel("Thumbnail last updated")
                .accessibilityValue(ThumbnailTimestampFormatter.exactText(for: updatedAt, now: now))
        }
    }

    private func chip(text: String) -> some View {
        Label {
            Text(text)
                .lineLimit(1)
        } icon: {
            Image(systemName: "clock.fill")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, Spacing.refS)
        .padding(.vertical, Spacing.refXS)
        .refGlassCapsule(tint: .black.opacity(0.52), interactive: interactive)
    }

    private func labelText(for updatedAt: Date, now: Date) -> String {
        if showsExactTime {
            return ThumbnailTimestampFormatter.exactText(for: updatedAt, now: now)
        }

        return ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now)
    }
}
