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
    /// When the issue comes back from a snooze. In the active list it is past:
    /// the issue came back on its own then.
    public var snoozedUntil: Date?
    /// When that snooze began.
    public var snoozedAt: Date?
    // Issue fields the inbox filters match on. `issueLabelIDs` is nil only on
    // servers from before those filters.
    public var issueProjectID: String?
    public var issueAssigneeType: ActorType?
    public var issueAssigneeID: String?
    /// `YYYY-MM-DD`, the issue's calendar day.
    public var issueDueDate: String?
    public var issueLabelIDs: [String]?

    public init(
        id: String, workspaceID: String, actorType: ActorType? = nil, actorID: String? = nil, type: InboxItemType,
        severity: InboxSeverity = .info, issueID: String? = nil, issueIdentifier: String? = nil, title: String,
        body: String? = nil, issueStatus: IssueStatus? = nil, issuePriority: IssuePriority? = nil,
        read: Bool = false, archived: Bool = false, createdAt: Date, details: [String: String] = [:],
        snoozedUntil: Date? = nil, snoozedAt: Date? = nil, issueProjectID: String? = nil,
        issueAssigneeType: ActorType? = nil, issueAssigneeID: String? = nil, issueDueDate: String? = nil,
        issueLabelIDs: [String]? = nil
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
        self.snoozedUntil = snoozedUntil
        self.snoozedAt = snoozedAt
        self.issueProjectID = issueProjectID
        self.issueAssigneeType = issueAssigneeType
        self.issueAssigneeID = issueAssigneeID
        self.issueDueDate = issueDueDate
        self.issueLabelIDs = issueLabelIDs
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
        case snoozedUntil = "snoozed_until"
        case snoozedAt = "snoozed_at"
        case issueProjectID = "issue_project_id"
        case issueAssigneeType = "issue_assignee_type"
        case issueAssigneeID = "issue_assignee_id"
        case issueDueDate = "issue_due_date"
        case issueLabelIDs = "issue_label_ids"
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
        snoozedUntil = try c.decodeIfPresent(Date.self, forKey: .snoozedUntil)
        snoozedAt = try c.decodeIfPresent(Date.self, forKey: .snoozedAt)
        issueProjectID = try c.decodeIfPresent(String.self, forKey: .issueProjectID)
        issueAssigneeType = try c.decodeIfPresent(ActorType.self, forKey: .issueAssigneeType)
        issueAssigneeID = try c.decodeIfPresent(String.self, forKey: .issueAssigneeID)
        issueDueDate = try c.decodeIfPresent(String.self, forKey: .issueDueDate)
        issueLabelIDs = try c.decodeIfPresent([String].self, forKey: .issueLabelIDs)
    }

    /// The row's group: one per issue, an issue-less notification on its own.
    public var groupKey: String { issueID ?? id }
}

/// One snoozed issue, from `GET /api/inbox/snoozed`, soonest back first.
public struct SnoozedInboxIssue: Codable, Hashable, Sendable, Identifiable {
    public var issueID: String
    public var issueIdentifier: String?
    public var issueTitle: String?
    public var issueStatus: IssueStatus?
    /// The notification to snooze or unsnooze the issue through.
    public var itemID: String
    public var snoozedUntil: Date
    public var snoozedAt: Date
    /// Notifications that arrived on the issue while it was snoozed.
    public var updates: Int

    public var id: String { issueID }

    public init(
        issueID: String, issueIdentifier: String? = nil, issueTitle: String? = nil, issueStatus: IssueStatus? = nil,
        itemID: String, snoozedUntil: Date, snoozedAt: Date, updates: Int = 0
    ) {
        self.issueID = issueID
        self.issueIdentifier = issueIdentifier
        self.issueTitle = issueTitle
        self.issueStatus = issueStatus
        self.itemID = itemID
        self.snoozedUntil = snoozedUntil
        self.snoozedAt = snoozedAt
        self.updates = updates
    }

    enum CodingKeys: String, CodingKey {
        case updates
        case issueID = "issue_id"
        case issueIdentifier = "issue_identifier"
        case issueTitle = "issue_title"
        case issueStatus = "issue_status"
        case itemID = "item_id"
        case snoozedUntil = "snoozed_until"
        case snoozedAt = "snoozed_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        issueID = try c.decode(String.self, forKey: .issueID)
        issueIdentifier = try c.decodeIfPresent(String.self, forKey: .issueIdentifier)
        issueTitle = try c.decodeIfPresent(String.self, forKey: .issueTitle)
        issueStatus = try c.decodeIfPresent(IssueStatus.self, forKey: .issueStatus)
        itemID = try c.decode(String.self, forKey: .itemID)
        snoozedUntil = try c.decode(Date.self, forKey: .snoozedUntil)
        snoozedAt = try c.decodeIfPresent(Date.self, forKey: .snoozedAt) ?? snoozedUntil
        updates = try c.decodeIfPresent(Int.self, forKey: .updates) ?? 0
    }
}

/// `POST /api/inbox/{id}/snooze` and `/unsnooze`.
public struct InboxSnoozeResponse: Codable, Sendable {
    public var issueID: String
    public var snoozedUntil: Date?
    public var count: Int?

    enum CodingKeys: String, CodingKey {
        case count
        case issueID = "issue_id"
        case snoozedUntil = "snoozed_until"
    }
}

/// One page of `GET /api/inbox/archived/page`: one row per issue, newest first.
public struct ArchivedInboxPage: Codable, Sendable {
    public var items: [InboxItem]
    public var nextCursor: String?
    public var hasMore: Bool

    public init(items: [InboxItem], nextCursor: String? = nil, hasMore: Bool = false) {
        self.items = items
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([InboxItem].self, forKey: .items) ?? []
        nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
        hasMore = try c.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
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
