import Foundation
import Observation

@MainActor
@Observable
public final class InboxStore {
    public private(set) var state: LoadState<[InboxItem]> = .idle
    /// Unread count for the current workspace, from the server's summary.
    public private(set) var unreadCount = 0
    /// Snoozed issues, soonest back first. Empty on servers without snooze.
    public private(set) var snoozed: [SnoozedInboxIssue] = []
    public var filters = InboxFilters() {
        didSet {
            if filters.agent != nil, oldValue.agent == nil { Task { [weak self] in await self?.refreshActiveIssues() } }
        }
    }
    /// Issues an agent is running on, read only by the agent filter.
    public private(set) var activeIssueIDs: Set<String> = []

    public var showUnreadOnly: Bool {
        get { filters.unreadOnly }
        set { filters.unreadOnly = newValue }
    }

    private let api: APIClient
    private let workspaceID: String
    private let now: @MainActor () -> Date

    public init(api: APIClient, workspaceID: String, now: @escaping @MainActor () -> Date = { Date() }) {
        self.api = api
        self.workspaceID = workspaceID
        self.now = now
    }

    private var activeItems: [InboxItem] { (state.value ?? []).filter { !$0.archived } }

    /// One row per issue, newest first (an issue back from a snooze counts from
    /// when it came back), snoozed issues left out, the filters applied.
    public var visibleItems: [InboxItem] {
        InboxFiltering.visibleRows(activeItems, filters: filters, activeIssueIDs: activeIssueIDs, now: now())
    }

    /// Counts for the filter sheet, each respecting every other dimension.
    public var facets: InboxFacetCounts {
        InboxFiltering.facetCounts(activeItems, filters: filters, activeIssueIDs: activeIssueIDs, now: now())
    }

    /// Rows the inbox would show with no filter, for "N other notifications".
    public var unfilteredCount: Int {
        InboxFiltering.visibleRows(activeItems, filters: InboxFilters(), now: now()).count
    }

    /// When the next snoozed issue comes back. Nothing on the server announces
    /// it, so the inbox refreshes itself then.
    public var nextWake: Date? {
        let current = now()
        let listed = snoozed.map(\.snoozedUntil)
        let local = activeItems.compactMap(\.snoozedUntil).filter { $0 > current }
        return (listed + local).min()
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            async let items = api.inbox()
            async let summary = api.inboxUnreadSummary()
            async let snoozed: Void = refreshSnoozed()
            if filters.agent != nil { await refreshActiveIssues() }
            state = .loaded(try await items)
            applySummary(try await summary)
            await snoozed
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func refreshUnreadCount() async {
        if let summary = try? await api.inboxUnreadSummary() { applySummary(summary) }
    }

    /// A server from before snooze has no list; that leaves it empty.
    public func refreshSnoozed() async {
        if let list = try? await api.snoozedInbox() { snoozed = list.sorted { $0.snoozedUntil < $1.snoozedUntil } }
    }

    private func refreshActiveIssues() async {
        if let agents = try? await api.workingAgents(type: .issue) { activeIssueIDs = Set(agents.flatMap(\.issueIDs)) }
    }

    private func applySummary(_ summary: [InboxWorkspaceUnread]) {
        unreadCount = summary.first { $0.workspaceID == workspaceID }?.count ?? 0
    }

    /// Waits until the next snoozed issue is due, then refreshes. Run it from
    /// a task keyed on `nextWake` so a new snooze restarts the wait.
    public func waitForWake() async {
        guard let wake = nextWake else { return }
        // The server compares against its own clock; give it a moment past the time.
        let delay = wake.timeIntervalSince(now()) + 1.5
        if delay > 0 {
            do { try await Task.sleep(for: .seconds(min(delay, 86_400))) } catch { return }
        }
        if now() >= wake { await refresh() }
    }

    /// Marks read before navigation so the row isn't unread in the push
    /// transition, rolling back if the server refuses. The server reads every
    /// unread notification on the issue, so the whole group goes read.
    public func markRead(_ item: InboxItem) async {
        guard !item.read else { return }
        let previous = state.value
        updateGroup(of: item) { $0.read = true }
        unreadCount = max(0, unreadCount - 1)
        do {
            // The response lacks the list's issue projection, so keep the row.
            _ = try await api.markInboxRead(id: item.id)
        } catch {
            if let previous { state = .loaded(previous) }
        }
        await refreshUnreadCount()
    }

    /// Archives the item's whole issue, as the server does.
    public func archive(_ item: InboxItem) async throws {
        _ = try await api.archiveInbox(id: item.id)
        updateGroup(of: item) { $0.archived = true }
        await refreshUnreadCount()
    }

    /// From a notification action, where only the ID is known.
    public func markRead(id: String) async {
        if let item = state.value?.first(where: { $0.id == id }) {
            await markRead(item)
        } else {
            _ = try? await api.markInboxRead(id: id)
            await refreshUnreadCount()
        }
    }

    public func archive(id: String) async {
        if let updated = try? await api.archiveInbox(id: id) { update(id) { $0 = updated } }
        await refreshUnreadCount()
    }

    /// Takes the item's issue out of the inbox until `until`, at once, putting
    /// it back if the server refuses. Re-snoozing a snoozed issue changes its time.
    public func snooze(_ item: InboxItem, until: Date) async throws {
        guard let issueID = item.issueID else { return }
        try await snooze(itemID: item.id, issueID: issueID, until: until) {
            SnoozedInboxIssue(
                issueID: issueID, issueIdentifier: item.issueIdentifier, issueTitle: item.title, issueStatus: item.issueStatus,
                itemID: item.id, snoozedUntil: until, snoozedAt: now())
        }
    }

    /// Changes when a snoozed issue comes back.
    public func snooze(_ entry: SnoozedInboxIssue, until: Date) async throws {
        try await snooze(itemID: entry.itemID, issueID: entry.issueID, until: until) {
            var copy = entry
            copy.snoozedUntil = until
            return copy
        }
    }

    private func snooze(
        itemID: String, issueID: String, until: Date, entry: () -> SnoozedInboxIssue
    ) async throws {
        let previousItems = state.value
        let previousSnoozed = snoozed
        let snoozedAt = now()
        let current = snoozed.first { $0.issueID == issueID }
        var next = entry()
        if let current { next.snoozedAt = current.snoozedAt }
        updateIssue(issueID) {
            $0.snoozedUntil = until
            $0.snoozedAt = current?.snoozedAt ?? snoozedAt
        }
        snoozed = (snoozed.filter { $0.issueID != issueID } + [next]).sorted { $0.snoozedUntil < $1.snoozedUntil }
        do {
            try await api.snoozeInbox(id: itemID, until: until)
        } catch {
            if let previousItems { state = .loaded(previousItems) }
            snoozed = previousSnoozed
            throw error
        }
        await refreshUnreadCount()
    }

    /// Brings a snoozed issue back now. `read` restores it as read, for undo.
    public func unsnooze(_ entry: SnoozedInboxIssue, read: Bool = false) async throws {
        let previous = snoozed
        snoozed.removeAll { $0.issueID == entry.issueID }
        updateIssue(entry.issueID) { $0.snoozedUntil = nil }
        do {
            try await api.unsnoozeInbox(id: entry.itemID, read: read)
        } catch {
            snoozed = previous
            throw error
        }
        await refresh()
    }

    public func markAllRead() async throws {
        try await api.markAllInboxRead()
        await refresh()
    }

    public func archiveAllRead() async throws {
        try await api.archiveAllReadInbox()
        await refresh()
    }

    /// Inbox events (snooze, unsnooze, archive and unarchive from any client
    /// included) can't be patched reliably from their payloads alone, so refetch.
    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "inbox": await refresh()
        case "issue" where event.type == "issue:deleted" || event.type == "issue:updated":
            // Rows denormalise issue fields; refetch only when a shown or snoozed row is affected.
            let issueID = event.payload?["issue"]?["id"]?.stringValue ?? event.payload?["issue_id"]?.stringValue
            if let issueID,
                state.value?.contains(where: { $0.issueID == issueID }) == true || snoozed.contains(where: { $0.issueID == issueID })
            {
                await refresh()
            }
        case "task" where filters.agent != nil: await refreshActiveIssues()
        default: break
        }
    }

    private func update(_ id: String, _ transform: (inout InboxItem) -> Void) {
        guard var items = state.value, let index = items.firstIndex(where: { $0.id == id }) else { return }
        transform(&items[index])
        state = .loaded(items)
    }

    private func updateGroup(of item: InboxItem, _ transform: (inout InboxItem) -> Void) {
        if let issueID = item.issueID { updateIssue(issueID, transform) } else { update(item.id, transform) }
    }

    private func updateIssue(_ issueID: String, _ transform: (inout InboxItem) -> Void) {
        guard var items = state.value else { return }
        for index in items.indices where items[index].issueID == issueID && !items[index].archived { transform(&items[index]) }
        state = .loaded(items)
    }
}
