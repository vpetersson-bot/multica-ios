import Foundation

public struct InboxItemType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let issueAssigned: InboxItemType = "issue_assigned"
    public static let statusChanged: InboxItemType = "status_changed"
    public static let newComment: InboxItemType = "new_comment"
    public static let mentioned: InboxItemType = "mentioned"
    public static let taskFailed: InboxItemType = "task_failed"
    public static let taskCompleted: InboxItemType = "task_completed"
    public static let agentBlocked: InboxItemType = "agent_blocked"
    public static let agentCompleted: InboxItemType = "agent_completed"
    public static let reviewRequested: InboxItemType = "review_requested"
    public static let reactionAdded: InboxItemType = "reaction_added"
}

public struct InboxSeverity: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let actionRequired: InboxSeverity = "action_required"
    public static let attention: InboxSeverity = "attention"
    public static let info: InboxSeverity = "info"
}

public struct InboxItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var actorType: ActorType?
    public var actorID: String?
    public var type: InboxItemType
    public var severity: InboxSeverity
    public var issueID: String?
    public var issueIdentifier: String?
    public var title: String
    public var body: String?
    public var issueStatus: IssueStatus?
    public var issuePriority: IssuePriority?
    public var read: Bool
    public var archived: Bool
    public var createdAt: Date
    public var details: [String: String]

    public init(
        id: String, workspaceID: String, actorType: ActorType? = nil, actorID: String? = nil, type: InboxItemType,
        severity: InboxSeverity = .info, issueID: String? = nil, issueIdentifier: String? = nil, title: String,
        body: String? = nil, issueStatus: IssueStatus? = nil, issuePriority: IssuePriority? = nil,
        read: Bool = false, archived: Bool = false, createdAt: Date, details: [String: String] = [:]
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.actorType = actorType
        self.actorID = actorID
        self.type = type
        self.severity = severity
        self.issueID = issueID
        self.issueIdentifier = issueIdentifier
        self.title = title
        self.body = body
        self.issueStatus = issueStatus
        self.issuePriority = issuePriority
        self.read = read
        self.archived = archived
        self.createdAt = createdAt
        self.details = details
    }

    enum CodingKeys: String, CodingKey {
        case id, type, severity, title, body, read, archived, details
        case workspaceID = "workspace_id"
        case actorType = "actor_type"
        case actorID = "actor_id"
        case issueID = "issue_id"
        case issueIdentifier = "issue_identifier"
        case issueStatus = "issue_status"
        case issuePriority = "issue_priority"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        actorType = try c.decodeIfPresent(ActorType.self, forKey: .actorType)
        actorID = try c.decodeIfPresent(String.self, forKey: .actorID)
        type = try c.decode(InboxItemType.self, forKey: .type)
        severity = try c.decodeIfPresent(InboxSeverity.self, forKey: .severity) ?? .info
        issueID = try c.decodeIfPresent(String.self, forKey: .issueID)
        issueIdentifier = try c.decodeIfPresent(String.self, forKey: .issueIdentifier)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body)
        issueStatus = try c.decodeIfPresent(IssueStatus.self, forKey: .issueStatus)
        issuePriority = try c.decodeIfPresent(IssuePriority.self, forKey: .issuePriority)
        read = try c.decodeIfPresent(Bool.self, forKey: .read) ?? false
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        // `details` values are strings on current servers; tolerate other scalars.
        let raw = try c.decodeIfPresent([String: JSONValue].self, forKey: .details) ?? [:]
        details = raw.compactMapValues(\.stringValue)
    }
}

public struct InboxWorkspaceUnread: Codable, Hashable, Sendable {
    public var workspaceID: String
    public var count: Int

    enum CodingKeys: String, CodingKey {
        case count
        case workspaceID = "workspace_id"
    }
}

public struct BulkCountResponse: Codable, Sendable {
    public var count: Int
}
