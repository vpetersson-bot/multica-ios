import Foundation

/// The built-in views at the top of the web Work sidebar. Like the web, they
/// are fixed filters over the workspace's issues, not views stored on the server.
public enum BuiltinIssueView: String, CaseIterable, Sendable, Hashable, Identifiable {
    case allIssues = "all_issues"
    /// Assigned to the viewer, or to an agent (or a squad led by an agent) they own.
    case myWork = "my_work"
    /// An agent is running on the issue right now.
    case working
    /// The viewer subscribes to the issue.
    case subscribed

    public var id: String { rawValue }

    /// Realtime events, beyond issue changes, after which the view's
    /// membership must be read again.
    public var membershipEvents: Set<String> {
        switch self {
        case .allIssues, .myWork: []
        case .working: ["task:queued", "task:dispatch", "task:running", "task:completed", "task:failed", "task:cancelled"]
        case .subscribed: ["subscriber:added", "subscriber:removed"]
        }
    }

    /// Fetches the view's issues, narrowed further by `query`.
    public func issues(api: APIClient, userID: String, query: IssueQuery) async throws -> [Issue] {
        switch self {
        case .allIssues:
            return try await api.issues(query).issues
        case .myWork:
            var assigned = query
            assigned.assigneeIDs = [userID]
            var involved = query
            involved.involvesUserID = userID
            async let direct = api.issues(assigned).issues
            async let indirect = api.issues(involved).issues
            return Self.merge(try await direct, try await indirect)
        case .working:
            let ids = try await api.workingAgents(type: .issue).flatMap(\.issueIDs)
            return try await Self.issues(api: api, ids: ids, query: query)
        case .subscribed:
            return try await Self.issues(api: api, ids: api.subscribedIssueIDs(), query: query)
        }
    }

    private static func issues(api: APIClient, ids: [String], query: IssueQuery) async throws -> [Issue] {
        var unique: [String] = []
        var seen: Set<String> = []
        for id in ids where seen.insert(id).inserted { unique.append(id) }
        guard !unique.isEmpty else { return [] }
        var query = query
        query.ids = unique
        return try await api.issues(query).issues
    }

    static func merge(_ lists: [Issue]...) -> [Issue] {
        var seen: Set<String> = []
        return lists.joined().filter { seen.insert($0.id).inserted }
    }
}
