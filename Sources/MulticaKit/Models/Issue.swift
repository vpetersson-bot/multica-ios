import Foundation

public struct IssueStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let backlog: IssueStatus = "backlog"
    public static let todo: IssueStatus = "todo"
    public static let inProgress: IssueStatus = "in_progress"
    public static let inReview: IssueStatus = "in_review"
    public static let done: IssueStatus = "done"
    public static let blocked: IssueStatus = "blocked"
    public static let cancelled: IssueStatus = "cancelled"

    /// Display order of the built-in statuses, matching the web board.
    public static let builtInOrder: [IssueStatus] = [.backlog, .todo, .inProgress, .inReview, .blocked, .done, .cancelled]
}

public struct IssueStatusCategory: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let unstarted: IssueStatusCategory = "unstarted"
    public static let started: IssueStatusCategory = "started"
    public static let done: IssueStatusCategory = "done"
    public static let closed: IssueStatusCategory = "closed"

    public var isOpen: Bool { self == .unstarted || self == .started }
}

public struct IssuePriority: OpenEnum, Comparable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let urgent: IssuePriority = "urgent"
    public static let high: IssuePriority = "high"
    public static let medium: IssuePriority = "medium"
    public static let low: IssuePriority = "low"
    public static let none: IssuePriority = "none"

    public static let allCases: [IssuePriority] = [.urgent, .high, .medium, .low, .none]

    /// Lower is more important; unknown priorities sort after `none`.
    public var rank: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }

    public static func < (lhs: IssuePriority, rhs: IssuePriority) -> Bool { lhs.rank < rhs.rank }
}

public struct IssueReference: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var identifier: String
    public var title: String
    public var status: IssueStatus
    public var closed: Bool?

    public init(id: String, identifier: String, title: String, status: IssueStatus, closed: Bool? = nil) {
        self.id = id
        self.identifier = identifier
        self.title = title
        self.status = status
        self.closed = closed
    }
}

public struct IssueReaction: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var issueID: String
    public var actorType: ActorType
    public var actorID: String
    public var emoji: String
    public var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, emoji
        case issueID = "issue_id"
        case actorType = "actor_type"
        case actorID = "actor_id"
        case createdAt = "created_at"
    }
}

public struct Issue: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var number: Int
    public var identifier: String
    public var title: String
    public var description: String?
    public var status: IssueStatus
    public var statusCategory: IssueStatusCategory?
    public var statusName: String?
    public var priority: IssuePriority
    public var assigneeType: ActorType?
    public var assigneeID: String?
    public var creatorType: ActorType
    public var creatorID: String
    public var parentIssueID: String?
    public var projectID: String?
    public var position: Double
    public var stage: Int?
    public var startDate: String?
    public var dueDate: String?
    public var labels: [IssueLabel]
    public var reactions: [IssueReaction]
    public var blockedBy: [IssueReference]
    public var blocking: [IssueReference]
    public var metadata: [String: JSONValue]
    /// Custom property values keyed by property definition ID.
    public var properties: [String: JSONValue] = [:]
    public var createdAt: Date
    public var updatedAt: Date
    public var lastActivityAt: Date?
    public var revision: Int?

    public init(
        id: String, workspaceID: String, number: Int, identifier: String, title: String, description: String? = nil,
        status: IssueStatus, statusCategory: IssueStatusCategory? = nil, statusName: String? = nil,
        priority: IssuePriority = .none, assigneeType: ActorType? = nil, assigneeID: String? = nil,
        creatorType: ActorType = .member, creatorID: String, parentIssueID: String? = nil, projectID: String? = nil,
        position: Double = 0, stage: Int? = nil, startDate: String? = nil, dueDate: String? = nil,
        labels: [IssueLabel] = [], reactions: [IssueReaction] = [], blockedBy: [IssueReference] = [],
        blocking: [IssueReference] = [], metadata: [String: JSONValue] = [:], createdAt: Date, updatedAt: Date,
        lastActivityAt: Date? = nil, revision: Int? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.number = number
        self.identifier = identifier
        self.title = title
        self.description = description
        self.status = status
        self.statusCategory = statusCategory
        self.statusName = statusName
        self.priority = priority
        self.assigneeType = assigneeType
        self.assigneeID = assigneeID
        self.creatorType = creatorType
        self.creatorID = creatorID
        self.parentIssueID = parentIssueID
        self.projectID = projectID
        self.position = position
        self.stage = stage
        self.startDate = startDate
        self.dueDate = dueDate
        self.labels = labels
        self.reactions = reactions
        self.blockedBy = blockedBy
        self.blocking = blocking
        self.metadata = metadata
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastActivityAt = lastActivityAt
        self.revision = revision
    }

    public var assignee: ActorRef? {
        guard let assigneeType, let assigneeID else { return nil }
        return ActorRef(type: assigneeType, id: assigneeID)
    }

    enum CodingKeys: String, CodingKey {
        case id, number, identifier, title, description, status, priority, position, stage, labels, reactions,
            blocking, metadata, revision, properties
        case workspaceID = "workspace_id"
        case statusCategory = "status_category"
        case statusName = "status_name"
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
        case creatorType = "creator_type"
        case creatorID = "creator_id"
        case parentIssueID = "parent_issue_id"
        case projectID = "project_id"
        case startDate = "start_date"
        case dueDate = "due_date"
        case blockedBy = "blocked_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case lastActivityAt = "last_activity_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        number = try c.decodeIfPresent(Int.self, forKey: .number) ?? 0
        identifier = try c.decodeIfPresent(String.self, forKey: .identifier) ?? ""
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        status = try c.decode(IssueStatus.self, forKey: .status)
        statusCategory = try c.decodeIfPresent(IssueStatusCategory.self, forKey: .statusCategory)
        statusName = try c.decodeIfPresent(String.self, forKey: .statusName)
        priority = try c.decodeIfPresent(IssuePriority.self, forKey: .priority) ?? .none
        assigneeType = try c.decodeIfPresent(ActorType.self, forKey: .assigneeType)
        assigneeID = try c.decodeIfPresent(String.self, forKey: .assigneeID)
        creatorType = try c.decodeIfPresent(ActorType.self, forKey: .creatorType) ?? .member
        creatorID = try c.decodeIfPresent(String.self, forKey: .creatorID) ?? ""
        parentIssueID = try c.decodeIfPresent(String.self, forKey: .parentIssueID)
        projectID = try c.decodeIfPresent(String.self, forKey: .projectID)
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        stage = try c.decodeIfPresent(Int.self, forKey: .stage)
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate)
        labels = try c.decodeIfPresent([IssueLabel].self, forKey: .labels) ?? []
        reactions = try c.decodeIfPresent([IssueReaction].self, forKey: .reactions) ?? []
        blockedBy = try c.decodeIfPresent([IssueReference].self, forKey: .blockedBy) ?? []
        blocking = try c.decodeIfPresent([IssueReference].self, forKey: .blocking) ?? []
        metadata = try c.decodeIfPresent([String: JSONValue].self, forKey: .metadata) ?? [:]
        properties = try c.decodeIfPresent([String: JSONValue].self, forKey: .properties) ?? [:]
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        lastActivityAt = try c.decodeIfPresent(Date.self, forKey: .lastActivityAt)
        revision = try c.decodeIfPresent(Int.self, forKey: .revision)
    }
}

public struct IssueList: Codable, Sendable {
    public var issues: [Issue]
    public var total: Int

    public init(issues: [Issue], total: Int) {
        self.issues = issues
        self.total = total
    }
}

public struct IssueStatusDefinition: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var key: IssueStatus
    public var name: String
    public var description: String?
    public var category: IssueStatusCategory
    public var color: String
    public var icon: String?
    public var isSystem: Bool
    public var position: Double
    public var archivedAt: Date?

    public init(
        id: String, key: IssueStatus, name: String, description: String? = nil, category: IssueStatusCategory,
        color: String, icon: String? = nil, isSystem: Bool = true, position: Double, archivedAt: Date? = nil
    ) {
        self.id = id
        self.key = key
        self.name = name
        self.description = description
        self.category = category
        self.color = color
        self.icon = icon
        self.isSystem = isSystem
        self.position = position
        self.archivedAt = archivedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, key, name, description, category, color, icon, position
        case isSystem = "is_system"
        case archivedAt = "archived_at"
    }
}

public struct IssueStatusList: Codable, Sendable {
    public var statuses: [IssueStatusDefinition]
}

/// Body of `POST /api/issues`.
public struct CreateIssueRequest: Encodable, Sendable {
    public var title: String
    public var description: String?
    public var status: IssueStatus?
    public var priority: IssuePriority?
    public var assigneeType: ActorType?
    public var assigneeID: String?
    public var parentIssueID: String?
    public var projectID: String?
    public var dueDate: String?
    public var labelIDs: [String]?
    public var attachmentIDs: [String]?

    public init(
        title: String, description: String? = nil, status: IssueStatus? = nil, priority: IssuePriority? = nil,
        assignee: ActorRef? = nil, parentIssueID: String? = nil, projectID: String? = nil, dueDate: String? = nil,
        labelIDs: [String]? = nil, attachmentIDs: [String]? = nil
    ) {
        self.title = title
        self.description = description
        self.status = status
        self.priority = priority
        self.assigneeType = assignee?.type
        self.assigneeID = assignee?.id
        self.parentIssueID = parentIssueID
        self.projectID = projectID
        self.dueDate = dueDate
        self.labelIDs = labelIDs
        self.attachmentIDs = attachmentIDs
    }

    enum CodingKeys: String, CodingKey {
        case title, description, status, priority
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
        case parentIssueID = "parent_issue_id"
        case projectID = "project_id"
        case dueDate = "due_date"
        case labelIDs = "label_ids"
        case attachmentIDs = "attachment_ids"
    }
}

/// Body of `PUT /api/issues/{id}`.
///
/// Fields distinguish "leave unchanged" (`.unchanged`, omitted from JSON) from
/// "clear" (`.clear`, sent as `null`), which the server treats differently for
/// assignee, project, parent and dates.
public struct UpdateIssueRequest: Encodable, Sendable {
    public var title: String?
    public var description: String?
    public var status: IssueStatus?
    public var priority: IssuePriority?
    public var assignee: FieldUpdate<ActorRef> = .unchanged
    public var projectID: FieldUpdate<String> = .unchanged
    public var parentIssueID: FieldUpdate<String> = .unchanged
    public var dueDate: FieldUpdate<String> = .unchanged
    public var startDate: FieldUpdate<String> = .unchanged
    /// Ordered stage among sibling sub-issues; `.clear` unstages.
    public var stage: FieldUpdate<Int> = .unchanged
    public var position: Double?
    /// Issue IDs to add as blockers, and to remove.
    public var blockedBy: [String]?
    public var removeBlockedBy: [String]?
    /// Uploads to bind to the issue alongside a description edit.
    public var attachmentIDs: [String]?

    public init(title: String? = nil, description: String? = nil, status: IssueStatus? = nil, priority: IssuePriority? = nil) {
        self.title = title
        self.description = description
        self.status = status
        self.priority = priority
    }

    enum CodingKeys: String, CodingKey {
        case title, description, status, priority
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
        case projectID = "project_id"
        case parentIssueID = "parent_issue_id"
        case dueDate = "due_date"
        case startDate = "start_date"
        case stage, position
        case blockedBy = "blocked_by"
        case removeBlockedBy = "remove_blocked_by"
        case attachmentIDs = "attachment_ids"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(priority, forKey: .priority)
        switch assignee {
        case .unchanged: break
        case .clear:
            try c.encodeNil(forKey: .assigneeType)
            try c.encodeNil(forKey: .assigneeID)
        case .set(let ref):
            try c.encode(ref.type, forKey: .assigneeType)
            try c.encode(ref.id, forKey: .assigneeID)
        }
        try projectID.encode(into: &c, forKey: .projectID)
        try parentIssueID.encode(into: &c, forKey: .parentIssueID)
        try dueDate.encode(into: &c, forKey: .dueDate)
        try startDate.encode(into: &c, forKey: .startDate)
        try stage.encode(into: &c, forKey: .stage)
        try c.encodeIfPresent(position, forKey: .position)
        try c.encodeIfPresent(blockedBy, forKey: .blockedBy)
        try c.encodeIfPresent(removeBlockedBy, forKey: .removeBlockedBy)
        try c.encodeIfPresent(attachmentIDs, forKey: .attachmentIDs)
    }
}

public enum FieldUpdate<Value: Sendable>: Sendable {
    case unchanged
    case clear
    case set(Value)
}

extension FieldUpdate where Value: Encodable {
    func encode<K: CodingKey>(into container: inout KeyedEncodingContainer<K>, forKey key: K) throws {
        switch self {
        case .unchanged: break
        case .clear: try container.encodeNil(forKey: key)
        case .set(let value): try container.encode(value, forKey: key)
        }
    }
}
