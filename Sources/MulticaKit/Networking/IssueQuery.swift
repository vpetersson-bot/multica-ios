import Foundation

/// Filters for `GET /api/issues`.
///
/// The server parses list filters as one comma-separated value per key
/// (repeated keys would collapse to the first), so arrays are joined here.
public struct IssueQuery: Hashable, Sendable {
    public enum SortField: String, Sendable {
        case position, status, priority, title
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case lastActivity = "last_activity"
        case dueDate = "due_date"
    }

    public var search: String?
    public var statuses: [IssueStatus] = []
    public var statusCategories: [IssueStatusCategory] = []
    public var priorities: [IssuePriority] = []
    public var assigneeIDs: [String] = []
    public var creatorID: String?
    public var createdByUserID: String?
    public var involvesUserID: String?
    public var projectID: String?
    public var labelIDs: [String] = []
    /// Restricts the list to these issues. An empty list matches nothing.
    public var ids: [String]?
    public var openOnly: Bool?
    public var topLevelOnly: Bool?
    public var sortBy: SortField?
    public var ascending: Bool?
    public var limit: Int?
    public var offset: Int?

    public init() {}

    /// The three scopes of the My Issues tab, matching the web page.
    public enum MyIssuesScope: String, CaseIterable, Sendable {
        case assigned, created, agents
    }

    public static func myIssues(_ scope: MyIssuesScope, userID: String) -> IssueQuery {
        var query = IssueQuery()
        switch scope {
        case .assigned: query.assigneeIDs = [userID]
        case .created: query.createdByUserID = userID
        case .agents: query.involvesUserID = userID
        }
        return query
    }

    public var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        func add(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { items.append(URLQueryItem(name: name, value: value)) }
        }
        func add(_ name: String, _ values: [String]) {
            if !values.isEmpty { items.append(URLQueryItem(name: name, value: values.joined(separator: ","))) }
        }
        add("q", search)
        add("statuses", statuses.map(\.rawValue))
        add("status_categories", statusCategories.map(\.rawValue))
        add("priorities", priorities.map(\.rawValue))
        if assigneeIDs.count == 1 { add("assignee_id", assigneeIDs[0]) } else { add("assignee_ids", assigneeIDs) }
        add("creator_id", creatorID)
        add("created_by_user_id", createdByUserID)
        add("involves_user_id", involvesUserID)
        add("project_id", projectID)
        add("label_ids", labelIDs)
        if let ids { items.append(URLQueryItem(name: "ids", value: ids.joined(separator: ","))) }
        add("open_only", openOnly.map(String.init))
        add("top_level_only", topLevelOnly.map(String.init))
        add("sort", sortBy?.rawValue)
        add("direction", ascending.map { $0 ? "asc" : "desc" })
        add("limit", limit.map(String.init))
        add("offset", offset.map(String.init))
        return items
    }
}
