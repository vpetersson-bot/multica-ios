import Foundation

extension APIClient {
    /// The most rows one page of `/table/rows` returns.
    public static let issueTablePageLimit = 100

    private struct GroupSpec: Encodable, Sendable { var kind: String }

    private struct Page: Encodable, Sendable {
        var limit: Int
        var cursor: String?
    }

    private struct GroupsBody: Encodable, Sendable {
        var query: IssueTableQuery
        var group: GroupSpec
        var page: Page
    }

    private struct Hierarchy: Encodable, Sendable { var enabled: Bool }

    private struct RowsBody: Encodable, Sendable {
        var query: IssueTableQuery
        var group: GroupSpec
        var group_key: String?
        var hierarchy: Hierarchy
        var parent_id: String?
        var page: Page

        func encode(to encoder: any Encoder) throws {
            enum Key: String, CodingKey { case query, group, group_key, hierarchy, parent_id, page }
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(query, forKey: .query)
            try c.encode(group, forKey: .group)
            // Both are required keys; null means "ungrouped" and "top level".
            try c.encode(group_key, forKey: .group_key)
            try c.encode(hierarchy, forKey: .hierarchy)
            try c.encode(parent_id, forKey: .parent_id)
            try c.encode(page, forKey: .page)
        }
    }

    /// Status columns with their full counts, in workflow order.
    public func issueTableStatusGroups(_ query: IssueTableQuery, limit: Int = 100) async throws -> IssueTableGroupsResponse {
        try await post(
            "/api/issues/table/groups", body: GroupsBody(query: query, group: GroupSpec(kind: "status"), page: Page(limit: limit)))
    }

    /// One page of a status column. Pass the previous page's `nextCursor` to continue.
    public func issueTableRows(_ query: IssueTableQuery, statusGroupKey: String?, limit: Int = 50, cursor: String? = nil)
        async throws -> IssueTableRowsResponse
    {
        try await post(
            "/api/issues/table/rows",
            body: RowsBody(
                query: query, group: GroupSpec(kind: statusGroupKey == nil ? "none" : "status"), group_key: statusGroupKey,
                hierarchy: Hierarchy(enabled: false), parent_id: nil,
                page: Page(limit: min(limit, Self.issueTablePageLimit), cursor: cursor)))
    }
}
