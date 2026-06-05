import SwiftUI

enum ThumbnailTimestampFormatter {
    static func compactText(for updatedAt: Date, now: Date) -> String {
        let elapsed = max(0, now.timeIntervalSince(updatedAt))
        if elapsed < 60 {
            return "Now"
        }

        let minutes = Int(elapsed / 60)
        if minutes < 60 {
            return "\(minutes)m"
        }

        let hours = Int(elapsed / 3_600)
        if hours < 24 {
            return "\(hours)h"
        }

        let days = Int(elapsed / 86_400)
        if days < 7 {
            return "\(days)d"
        }

        return updatedAt.formatted(.dateTime.month(.abbreviated).day())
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

    @State private var showsExactTime = false

    var body: some View {
        if let updatedAt {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showsExactTime.toggle()
                    }
                } label: {
                    Label {
                        Text(labelText(for: updatedAt, now: timeline.date))
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "clock.fill")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Spacing.refS)
                    .padding(.vertical, Spacing.refXS)
                    .refGlassCapsule(tint: .black.opacity(0.52), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thumbnail last updated")
                .accessibilityValue(ThumbnailTimestampFormatter.exactText(for: updatedAt, now: timeline.date))
            }
        }
    }

    private func labelText(for updatedAt: Date, now: Date) -> String {
        if showsExactTime {
            return ThumbnailTimestampFormatter.exactText(for: updatedAt, now: now)
        }

        return ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now)
    }
}
