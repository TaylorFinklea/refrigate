import SwiftUI
import SwiftData

struct EventsListScreen: View {
    // A bare @Query fetches every cached event. Filtering + sorting happen in
    // a computed property below rather than via a #Predicate / sort key path:
    // the #Predicate macro and SortDescriptor key paths over a non-Sendable
    // @Model class trip Swift 6 strict-concurrency checking. The prune cap
    // keeps the row count bounded (<=1000), so in-memory filtering is cheap.
    @Query private var allEvents: [CachedEvent]

    private let filter: EventFilter
    private let thumbnails: ThumbnailService
    private let snapshotURL: (CachedEvent) -> URL
    private let onRefresh: () async -> Void
    private let onLoadMore: () async -> Void
    private let onSelect: (CachedEvent) -> Void
    private let onOpenFilter: () -> Void
    private let activeFilterCount: Int

    init(
        filter: EventFilter,
        thumbnails: ThumbnailService,
        snapshotURL: @escaping (CachedEvent) -> URL,
        onRefresh: @escaping () async -> Void,
        onLoadMore: @escaping () async -> Void,
        onSelect: @escaping (CachedEvent) -> Void,
        onOpenFilter: @escaping () -> Void,
        activeFilterCount: Int
    ) {
        self.filter = filter
        self.thumbnails = thumbnails
        self.snapshotURL = snapshotURL
        self.onRefresh = onRefresh
        self.onLoadMore = onLoadMore
        self.onSelect = onSelect
        self.onOpenFilter = onOpenFilter
        self.activeFilterCount = activeFilterCount
    }

    /// Cached events narrowed by the active filter, newest first.
    private var events: [CachedEvent] {
        let cameras = filter.cameras
        let labels = filter.labels
        let cutoff = filter.range.cutoff()
        return allEvents
            .filter { event in
                (cameras.isEmpty || cameras.contains(event.camera))
                    && (labels.isEmpty || labels.contains(event.label))
                    && event.startTime >= cutoff
            }
            .sorted { $0.startTime > $1.startTime }
    }

    var body: some View {
        Group {
            if events.isEmpty {
                RefStateView(style: .empty(
                    title: "No Events",
                    message: "Nothing matches the current filter yet.",
                    systemImage: "sparkles"
                ))
            } else {
                List {
                    ForEach(dayGroups, id: \.day) { group in
                        Section(group.title) {
                            ForEach(group.events) { event in
                                Button { onSelect(event) } label: {
                                    EventRow(
                                        event: event,
                                        snapshotURL: snapshotURL(event),
                                        thumbnails: thumbnails
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    loadMoreFooter
                }
            }
        }
        .navigationTitle("Events")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onOpenFilter()
                } label: {
                    Label(
                        "Filter",
                        systemImage: activeFilterCount > 0
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle"
                    )
                }
            }
        }
        .task { await onRefresh() }
        .refreshable { await onRefresh() }
    }

    private var loadMoreFooter: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .listRowSeparator(.hidden)
        .task { await onLoadMore() }
    }

    private struct DayGroup {
        let day: Date
        let title: String
        let events: [CachedEvent]
    }

    private var dayGroups: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: events) {
            calendar.startOfDay(for: $0.startTime)
        }
        return grouped.keys.sorted(by: >).map { day in
            DayGroup(day: day, title: dayTitle(day), events: grouped[day] ?? [])
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month().day())
    }
}
