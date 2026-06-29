import SwiftUI

/// The Review feed — Frigate 0.14+ alerts/detections, grouped by day. Tap a row
/// to open the camera at that moment; long-press to mark reviewed. Unreviewed
/// items read brighter; reviewed ones dim.
struct SignalReviewScreen: View {
    enum LoadState: Equatable { case loading, loaded, failed(String) }

    let items: [ReviewItem]
    var state: LoadState = .loaded
    var thumbnails: ThumbnailService? = nil
    var thumbnailURL: (ReviewItem) -> URL? = { _ in nil }
    var onSelect: (ReviewItem) -> Void = { _ in }
    var onMarkReviewed: (ReviewItem) -> Void = { _ in }
    var onRefresh: () async -> Void = {}

    private var unreviewedCount: Int { items.filter { !$0.hasBeenReviewed }.count }

    private var groups: [(day: Date, items: [ReviewItem])] {
        let cal = Calendar.current
        return Dictionary(grouping: items) { cal.startOfDay(for: $0.start) }
            .map { (day: $0.key, items: $0.value.sorted { $0.start > $1.start }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .background(Color.signalBg.ignoresSafeArea())
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Review")
                    .font(.signal(30, .bold)).tracking(-0.6)
                    .foregroundStyle(Color.signalFg)
                Text("\(items.count) items · \(unreviewedCount) new")
                    .font(.signal(13))
                    .foregroundStyle(Color.signalMuted)
            }
            Spacer()
        }
        .padding(.horizontal, 22).padding(.top, 6)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading where items.isEmpty:
            Spacer(); ProgressView().controlSize(.large).tint(Color.signalAccent); Spacer()
        case .failed(let message) where items.isEmpty:
            Spacer()
            ContentUnavailableView {
                Label("Couldn't load review", systemImage: "exclamationmark.triangle")
            } description: { Text(message) }
            .foregroundStyle(Color.signalFg)
            Spacer()
        default:
            if items.isEmpty {
                Spacer()
                ContentUnavailableView("Nothing to review", systemImage: "checkmark.seal")
                    .foregroundStyle(Color.signalMuted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        ForEach(groups, id: \.day) { group in
                            Section {
                                ForEach(group.items) { item in row(item) }
                            } header: {
                                dayHeader(group.day)
                            }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
                }
                .refreshable { await onRefresh() }
            }
        }
    }

    private func dayHeader(_ day: Date) -> some View {
        Text(dayLabel(day))
            .font(.signal(12, .semibold))
            .foregroundStyle(Color.signalMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(Color.signalBg)
    }

    private func row(_ item: ReviewItem) -> some View {
        Button { onSelect(item) } label: {
            HStack(spacing: 11) {
                SignalSnapshot(url: thumbnailURL(item), thumbnails: thumbnails, maxHeight: 160)
                    .frame(width: 84, height: 53)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.signalHairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        severityBadge(item.severity)
                        Text(cameraName(item.camera))
                            .font(.signal(14, .semibold))
                            .foregroundStyle(Color.signalFg)
                            .lineLimit(1)
                    }
                    if !item.objects.isEmpty {
                        Text(item.objects.map { $0.capitalized }.joined(separator: ", "))
                            .font(.signal(11))
                            .foregroundStyle(Color.signalMuted)
                            .lineLimit(1)
                    }
                    Text(item.start.formatted(.dateTime.hour().minute()))
                        .font(.signalMono(10))
                        .foregroundStyle(Color.signalMutedDim)
                }
                Spacer(minLength: 0)
                if !item.hasBeenReviewed {
                    Circle().fill(Color.signalAccent).frame(width: 8, height: 8)
                }
            }
            .padding(.vertical, 8)
            .opacity(item.hasBeenReviewed ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                onMarkReviewed(item)
            } label: {
                Label(item.hasBeenReviewed ? "Mark unreviewed" : "Mark reviewed",
                      systemImage: item.hasBeenReviewed ? "circle" : "checkmark.circle")
            }
        }
    }

    private func severityBadge(_ severity: ReviewItem.Severity) -> some View {
        let isAlert = severity == .alert
        return Text(isAlert ? "ALERT" : "DETECT")
            .font(.signalMono(8, .bold))
            .foregroundStyle(Color.black.opacity(0.9))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(isAlert ? Color.signalDanger : Color.signalAccent, in: RoundedRectangle(cornerRadius: 4))
    }

    private func cameraName(_ raw: String) -> String {
        Camera(name: raw, enabled: true, trackedObjects: [], hasAudio: false).displayName
    }

    private func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month().day())
    }
}
