import Foundation

// Snooze and the archive, following the web client in `packages/core/api`.
// The list, read and archive calls live with the other core endpoints.

extension APIClient {
    private struct SnoozeBody: Codable, Sendable { var until: String }
    private struct UnsnoozeBody: Codable, Sendable { var read: Bool }

    /// The caller's snoozed issues, soonest back first.
    public func snoozedInbox() async throws -> [SnoozedInboxIssue] { try await get("/api/inbox/snoozed") }

    /// Takes the item's whole issue out of the inbox until `until` (in the
    /// future, within a year). Snoozing a snoozed issue changes its time.
    @discardableResult
    public func snoozeInbox(id: String, until: Date) async throws -> InboxSnoozeResponse {
        try await post("/api/inbox/\(id)/snooze", body: SnoozeBody(until: until.formatted(.iso8601)))
    }

    /// Ends the snooze on the item's issue now. `read` restores it as read,
    /// which is how undoing a snooze puts back the state it had.
    @discardableResult
    public func unsnoozeInbox(id: String, read: Bool = false) async throws -> InboxSnoozeResponse {
        try await post("/api/inbox/\(id)/unsnooze", body: UnsnoozeBody(read: read))
    }

    /// One page of the archive, one row per issue, filtered on the server.
    public func archivedInboxPage(
        filters: InboxFilters, cursor: String? = nil, limit: Int = 50, now: Date = Date()
    ) async throws -> ArchivedInboxPage {
        var query = filters.forArchive.archivedQuery(now: now)
        query.append(URLQueryItem(name: "limit", value: String(limit)))
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await get("/api/inbox/archived/page", query: query)
    }

    /// Faceted counts for the archive's filter menu.
    public func archivedInboxFacets(filters: InboxFilters, now: Date = Date()) async throws -> InboxFacetCounts {
        try await get("/api/inbox/archived/facets", query: filters.forArchive.archivedQuery(now: now))
    }

    /// Moves the item's issue back to the inbox.
    public func unarchiveInbox(id: String) async throws -> InboxItem { try await post("/api/inbox/\(id)/unarchive") }
}
