import Foundation
import Observation

/// The inbox's Archived view: one row per archived issue, filtered and paged
/// on the server, with faceted counts for its filter sheet. The server keeps
/// it and the active inbox mutually exclusive per issue.
@MainActor
@Observable
public final class ArchivedInboxStore {
    public private(set) var state: LoadState<[InboxItem]> = .idle
    public private(set) var facets = InboxFacetCounts()
    public private(set) var hasMore = false
    public private(set) var isLoadingMore = false
    /// Every dimension but the agent one, which the archive doesn't have.
    public var filters = InboxFilters()

    private let api: APIClient
    private let now: @MainActor () -> Date
    private var nextCursor: String?
    /// Bumped by every first-page load, so a slow answer for old filters is dropped.
    private var generation = 0

    public init(api: APIClient, now: @escaping @MainActor () -> Date = { Date() }) {
        self.api = api
        self.now = now
    }

    public var items: [InboxItem] { state.value ?? [] }

    /// Loads the first page and the facets for the current filters.
    public func refresh() async {
        generation += 1
        let current = generation
        let filters = filters.forArchive
        let date = now()
        if state.value == nil { state = .loading }
        do {
            async let page = api.archivedInboxPage(filters: filters, now: date)
            async let facets = try? api.archivedInboxFacets(filters: filters, now: date)
            let loaded = try await page
            let counts = await facets
            guard current == generation else { return }
            state = .loaded(loaded.items)
            nextCursor = loaded.nextCursor
            hasMore = loaded.hasMore && loaded.nextCursor != nil
            if let counts { self.facets = counts }
        } catch is CancellationError {
        } catch {
            guard current == generation else { return }
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Appends the next page. The cursor is tied to the filters it was made for.
    public func loadMore() async {
        guard hasMore, !isLoadingMore, let cursor = nextCursor else { return }
        let current = generation
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await api.archivedInboxPage(filters: filters.forArchive, cursor: cursor, now: now())
            guard current == generation else { return }
            let known = Set(items.map(\.groupKey))
            state = .loaded(items + page.items.filter { !known.contains($0.groupKey) })
            nextCursor = page.nextCursor
            hasMore = page.hasMore && page.nextCursor != nil
        } catch {}
    }

    /// Moves the item's issue back to the inbox: the row leaves at once and
    /// comes back if the server refuses.
    public func unarchive(_ item: InboxItem) async throws {
        let previous = state.value
        state = .loaded(items.filter { $0.groupKey != item.groupKey })
        do {
            _ = try await api.unarchiveInbox(id: item.id)
        } catch {
            if let previous { state = .loaded(previous) }
            throw error
        }
        if let counts = try? await api.archivedInboxFacets(filters: filters.forArchive, now: now()) { facets = counts }
    }

    /// Any inbox event can move an issue in or out of the archive; refetch
    /// once the view has loaded. A deleted issue takes its rows with it.
    public func apply(_ event: RealtimeEvent) async {
        guard state.value != nil else { return }
        switch event.type {
        case "issue:deleted":
            if let issueID = event.payload?["issue_id"]?.stringValue ?? event.payload?["issue"]?["id"]?.stringValue {
                state = .loaded(items.filter { $0.issueID != issueID })
            }
        default:
            if event.domain == "inbox" { await refresh() }
        }
    }
}
