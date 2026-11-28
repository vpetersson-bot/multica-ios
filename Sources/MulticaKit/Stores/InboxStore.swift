import Foundation
import Observation

@MainActor
@Observable
public final class InboxStore {
    public private(set) var state: LoadState<[InboxItem]> = .idle
    /// Unread count for the current workspace, from the server's summary.
    public private(set) var unreadCount = 0
    public var showUnreadOnly = false

    private let api: APIClient
    private let workspaceID: String

    public init(api: APIClient, workspaceID: String) {
        self.api = api
        self.workspaceID = workspaceID
    }

    /// Newest first, archived items hidden, optionally only unread.
    public var visibleItems: [InboxItem] {
        (state.value ?? [])
            .filter { !$0.archived && (!showUnreadOnly || !$0.read) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            async let items = api.inbox()
            async let summary = api.inboxUnreadSummary()
            state = .loaded(try await items)
            applySummary(try await summary)
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func refreshUnreadCount() async {
        if let summary = try? await api.inboxUnreadSummary() { applySummary(summary) }
    }

    private func applySummary(_ summary: [InboxWorkspaceUnread]) {
        unreadCount = summary.first { $0.workspaceID == workspaceID }?.count ?? 0
    }

    /// Marks read before navigation so the row isn't unread in the push
    /// transition, rolling back if the server refuses.
    public func markRead(_ item: InboxItem) async {
        guard !item.read else { return }
        let previous = state.value
        update(item.id) { $0.read = true }
        unreadCount = max(0, unreadCount - 1)
        do {
            let updated = try await api.markInboxRead(id: item.id)
            update(item.id) { $0 = updated }
        } catch {
            if let previous { state = .loaded(previous) }
        }
        await refreshUnreadCount()
    }

    public func archive(_ item: InboxItem) async throws {
        let updated = try await api.archiveInbox(id: item.id)
        update(item.id) { $0 = updated }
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

    public func markAllRead() async throws {
        try await api.markAllInboxRead()
        await refresh()
    }

    public func archiveAllRead() async throws {
        try await api.archiveAllReadInbox()
        await refresh()
    }

    /// Inbox events can't be patched reliably from their payloads alone, so refetch.
    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "inbox": await refresh()
        case "issue" where event.type == "issue:deleted" || event.type == "issue:updated":
            // Rows denormalise issue status/priority; refetch only when a shown row is affected.
            let issueID = event.payload?["issue"]?["id"]?.stringValue ?? event.payload?["issue_id"]?.stringValue
            if let issueID, state.value?.contains(where: { $0.issueID == issueID }) == true { await refresh() }
        default: break
        }
    }

    private func update(_ id: String, _ transform: (inout InboxItem) -> Void) {
        guard var items = state.value, let index = items.firstIndex(where: { $0.id == id }) else { return }
        transform(&items[index])
        state = .loaded(items)
    }
}
