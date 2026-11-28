import Foundation

public struct AutopilotStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let active: AutopilotStatus = "active"
    public static let paused: AutopilotStatus = "paused"
    public static let archived: AutopilotStatus = "archived"
}

/// What a run does: file an issue for the assignee, or run without one.
public struct AutopilotExecutionMode: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let createIssue: AutopilotExecutionMode = "create_issue"
    public static let runOnly: AutopilotExecutionMode = "run_only"
}

/// A recurring or triggered job that files issues for (or runs) an agent or squad.
public struct Autopilot: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var description: String?
    public var projectID: String?
    public var assigneeType: ActorType
    public var assigneeID: String
    public var status: AutopilotStatus
    public var pauseReason: String?
    public var executionMode: AutopilotExecutionMode
    public var triggerKinds: [String]
    public var lastRunAt: Date?
    public var nextRunAt: Date?
    public var lastRunStatus: String?
    public var issueTitleTemplate: String?
    /// Whether the signed-in member may edit, trigger or delete it. Nil on
    /// older servers, which the app treats as allowed: the server is the gate.
    public var canWrite: Bool?
    /// Whether the signed-in member may grant and revoke access: the
    /// creator and workspace owners and admins, not granted collaborators.
    /// Detail only; nil falls back to `canWrite`.
    public var canManageAccess: Bool?
    /// Members auto-subscribed to the issues it files. Nil when not sent.
    public var subscribers: [AutopilotSubscriber]?
    public var createdByType: ActorType?
    public var createdByID: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, title: String, description: String? = nil, projectID: String? = nil, assigneeType: ActorType = .agent,
        assigneeID: String, status: AutopilotStatus = .active, pauseReason: String? = nil,
        executionMode: AutopilotExecutionMode = .createIssue,
        triggerKinds: [String] = [], lastRunAt: Date? = nil, nextRunAt: Date? = nil, lastRunStatus: String? = nil,
        issueTitleTemplate: String? = nil, canWrite: Bool? = nil, canManageAccess: Bool? = nil,
        subscribers: [AutopilotSubscriber]? = nil, createdByType: ActorType? = .member, createdByID: String? = nil,
        createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.projectID = projectID
        self.assigneeType = assigneeType
        self.assigneeID = assigneeID
        self.status = status
        self.pauseReason = pauseReason
        self.executionMode = executionMode
        self.triggerKinds = triggerKinds
        self.lastRunAt = lastRunAt
        self.nextRunAt = nextRunAt
        self.lastRunStatus = lastRunStatus
        self.issueTitleTemplate = issueTitleTemplate
        self.canWrite = canWrite
        self.canManageAccess = canManageAccess
        self.subscribers = subscribers
        self.createdByType = createdByType
        self.createdByID = createdByID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var assignee: ActorRef { ActorRef(type: assigneeType, id: assigneeID) }

    /// Edit, Run Now and Delete are offered unless the server says no.
    public var isWritable: Bool { canWrite != false }

    /// Whether the access list may be changed; falls back to write access
    /// on servers that don't say.
    public var canChangeAccess: Bool { canManageAccess ?? isWritable }

    /// The subscribed members' user IDs, in the server's order.
    public var subscriberIDs: [String] { (subscribers ?? []).filter { $0.userType == "member" }.map(\.userID) }

    enum CodingKeys: String, CodingKey {
        case id, title, description, status
        case projectID = "project_id"
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
        case pauseReason = "pause_reason"
        case executionMode = "execution_mode"
        case triggerKinds = "trigger_kinds"
        case lastRunAt = "last_run_at"
        case nextRunAt = "next_run_at"
        case lastRunStatus = "last_run_status"
        case issueTitleTemplate = "issue_title_template"
        case canWrite = "can_write"
        case canManageAccess = "can_manage_access"
        case subscribers
        case createdByType = "created_by_type"
        case createdByID = "created_by_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        projectID = try c.decodeIfPresent(String.self, forKey: .projectID)
        assigneeType = try c.decodeIfPresent(ActorType.self, forKey: .assigneeType) ?? .agent
        assigneeID = try c.decodeIfPresent(String.self, forKey: .assigneeID) ?? ""
        status = try c.decodeIfPresent(AutopilotStatus.self, forKey: .status) ?? .active
        pauseReason = try c.decodeIfPresent(String.self, forKey: .pauseReason)
        executionMode = try c.decodeIfPresent(AutopilotExecutionMode.self, forKey: .executionMode) ?? .createIssue
        triggerKinds = try c.decodeIfPresent([String].self, forKey: .triggerKinds) ?? []
        lastRunAt = try c.decodeIfPresent(Date.self, forKey: .lastRunAt)
        nextRunAt = try c.decodeIfPresent(Date.self, forKey: .nextRunAt)
        lastRunStatus = try c.decodeIfPresent(String.self, forKey: .lastRunStatus)
        issueTitleTemplate = try c.decodeIfPresent(String.self, forKey: .issueTitleTemplate)
        canWrite = try c.decodeIfPresent(Bool.self, forKey: .canWrite)
        canManageAccess = try c.decodeIfPresent(Bool.self, forKey: .canManageAccess)
        subscribers = try? c.decodeIfPresent([AutopilotSubscriber].self, forKey: .subscribers)
        createdByType = try c.decodeIfPresent(ActorType.self, forKey: .createdByType)
        createdByID = try c.decodeIfPresent(String.self, forKey: .createdByID)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }
}

public struct AutopilotList: Codable, Sendable {
    public var autopilots: [Autopilot]
    public var total: Int

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autopilots = (try? c.decodeIfPresent([Autopilot].self, forKey: .autopilots)) ?? []
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? autopilots.count
    }
}
