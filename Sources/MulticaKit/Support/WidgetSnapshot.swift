import Foundation

/// What the Home Screen and Lock Screen widgets show, written by the app
/// whenever it refreshes and read by the widget extension through the shared
/// app group. Widgets never hold the session token or call the server.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct IssueSummary: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var identifier: String
        public var title: String
        public var status: String
        public var priority: String

        public init(id: String, identifier: String, title: String, status: String, priority: String) {
            self.id = id
            self.identifier = identifier
            self.title = title
            self.status = status
            self.priority = priority
        }

        public init(_ issue: Issue) {
            self.init(
                id: issue.id, identifier: issue.identifier, title: issue.title, status: issue.status.rawValue,
                priority: issue.priority.rawValue)
        }
    }

    public var workspaceName: String
    public var workspaceSlug: String
    public var inboxUnread: Int
    public var openIssueCount: Int
    /// The first few open issues, most urgent first.
    public var openIssues: [IssueSummary]
    public var updatedAt: Date

    public init(
        workspaceName: String, workspaceSlug: String, inboxUnread: Int, openIssueCount: Int, openIssues: [IssueSummary],
        updatedAt: Date
    ) {
        self.workspaceName = workspaceName
        self.workspaceSlug = workspaceSlug
        self.inboxUnread = inboxUnread
        self.openIssueCount = openIssueCount
        self.openIssues = openIssues
        self.updatedAt = updatedAt
    }

    public static let maxIssues = 6
    public static let storageKey = "widgetSnapshot"

    /// Builds a snapshot, ordering issues by priority then most recently updated.
    public static func make(
        workspace: Workspace, inboxUnread: Int, openIssues: [Issue], total: Int? = nil, now: Date = Date()
    ) -> WidgetSnapshot {
        let ordered = openIssues.sorted {
            let left = priorityRank($0.priority.rawValue)
            let right = priorityRank($1.priority.rawValue)
            if left != right { return left < right }
            return $0.updatedAt > $1.updatedAt
        }
        return WidgetSnapshot(
            workspaceName: workspace.name, workspaceSlug: workspace.slug, inboxUnread: inboxUnread,
            openIssueCount: total ?? openIssues.count, openIssues: ordered.prefix(maxIssues).map(IssueSummary.init),
            updatedAt: now)
    }

    static func priorityRank(_ priority: String) -> Int {
        switch priority {
        case "urgent": 0
        case "high": 1
        case "medium": 2
        case "low": 3
        default: 4
        }
    }

    /// Placeholder content for the widget gallery and redacted previews.
    public static let preview = WidgetSnapshot(
        workspaceName: "Acme", workspaceSlug: "acme", inboxUnread: 3, openIssueCount: 5,
        openIssues: [
            IssueSummary(id: "1", identifier: "ACME-42", title: "Ship the onboarding flow", status: "in_progress", priority: "high"),
            IssueSummary(id: "2", identifier: "ACME-38", title: "Fix flaky sync test", status: "todo", priority: "medium"),
            IssueSummary(id: "3", identifier: "ACME-35", title: "Write release notes", status: "in_review", priority: "low"),
        ],
        updatedAt: Date(timeIntervalSince1970: 1_800_000_000))

    public static func load(from defaults: UserDefaults) -> WidgetSnapshot? {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder.multica.decode(WidgetSnapshot.self, from: $0) }
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder.multica.encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    /// Signed out: widgets show a sign-in prompt instead of stale data.
    public static func clear(in defaults: UserDefaults) { defaults.removeObject(forKey: storageKey) }
}
