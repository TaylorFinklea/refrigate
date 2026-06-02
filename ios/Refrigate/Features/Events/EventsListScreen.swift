import SwiftUI
import SwiftData

/// Where the events feed is in its pagination lifecycle. The list footer
/// branches on this so a finished feed doesn't spin a "loading" indicator
/// forever and a failed page surfaces a Retry instead of silently stalling.
enum LoadMorePhase: Equatable {
    case idle
    case loading
    case endReached
    case failed(String)
}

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
    @Binding private var selection: CachedEvent?
    private let onOpenFilter: () -> Void
    private let activeFilterCount: Int
    private let isInitialLoading: Bool
    private let loadMorePhase: LoadMorePhase

    init(
        filter: EventFilter,
        thumbnails: ThumbnailService,
        snapshotURL: @escaping (CachedEvent) -> URL,
        onRefresh: @escaping () async -> Void,
        onLoadMore: @escaping () async -> Void,
        selection: Binding<CachedEvent?>,
        onOpenFilter: @escaping () -> Void,
        activeFilterCount: Int,
        isInitialLoading: Bool = false,
        loadMorePhase: LoadMorePhase = .idle
    ) {
        self.filter = filter
        self.thumbnails = thumbnails
        self.snapshotURL = snapshotURL
        self.onRefresh = onRefresh
        self.onLoadMore = onLoadMore
        self._selection = selection
        self.onOpenFilter = onOpenFilter
        self.activeFilterCount = activeFilterCount
        self.isInitialLoading = isInitialLoading
        self.loadMorePhase = loadMorePhase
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
                if isInitialLoading {
                    RefStateView(style: .loading(message: "Loading events…"))
                } else {
                    RefStateView(style: .empty(
                        title: activeFilterCount > 0 ? "No Matching Events" : "No Events",
                        message: activeFilterCount > 0
                            ? "Try a wider time range or remove some filters."
                            : "Frigate hasn't recorded any events yet.",
                        systemImage: "sparkles"
                    ))
                }
            } else {
                // List(selection:) tags rows by CachedEvent so a tap on iPhone
                // pushes EventDetail and a tap on iPad updates the detail
                // column. Same code, both form factors. The previous
                // Button-based pattern silently did nothing on iPhone because
                // NavigationSplitView needs a selection signal to push.
                List(selection: $selection) {
                    ForEach(dayGroups, id: \.day) { group in
                        Section(group.title) {
                            ForEach(group.events) { event in
                                EventRow(
                                    event: event,
                                    snapshotURL: snapshotURL(event),
                                    thumbnails: thumbnails
                                )
                                .tag(event)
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

    @ViewBuilder
    private var loadMoreFooter: some View {
        switch loadMorePhase {
        case .idle:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowSeparator(.hidden)
            .task { await onLoadMore() }
        case .loading:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowSeparator(.hidden)
        case .endReached:
            HStack {
                Spacer()
                Text("End of history")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .listRowSeparator(.hidden)
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") {
                    Task { await onLoadMore() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
        }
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
