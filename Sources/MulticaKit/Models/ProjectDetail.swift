import Foundation

/// Who can see a project: the whole workspace, or only its members.
public struct ProjectVisibility: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let workspace: ProjectVisibility = "workspace"
    public static let `private`: ProjectVisibility = "private"
}

// MARK: - Progress (`GET /api/projects/{id}/progress`)

public struct ProjectProgressAssignee: Codable, Hashable, Sendable {
    /// Both nil for unassigned issues.
    public var assigneeType: ActorType?
    public var assigneeID: String?
    public var scope: Int
    public var completed: Int
    public var started: Int

    public init(assigneeType: ActorType?, assigneeID: String?, scope: Int, completed: Int, started: Int = 0) {
        self.assigneeType = assigneeType
        self.assigneeID = assigneeID
        self.scope = scope
        self.completed = completed
        self.started = started
    }

    /// The assignee, or nil for the unassigned row.
    public var actor: ActorRef? {
        guard let assigneeType, let assigneeID, !assigneeID.isEmpty else { return nil }
        return ActorRef(type: assigneeType, id: assigneeID)
    }

    enum CodingKeys: String, CodingKey {
        case scope, completed, started
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
    }
}

/// Issues carrying one label; an issue with several labels counts under each.
public struct ProjectProgressLabel: Codable, Hashable, Sendable {
    /// Nil for the issues with no label.
    public var labelID: String?
    public var scope: Int
    public var completed: Int
    public var started: Int

    public init(labelID: String?, scope: Int, completed: Int, started: Int = 0) {
        self.labelID = labelID
        self.scope = scope
        self.completed = completed
        self.started = started
    }

    enum CodingKeys: String, CodingKey {
        case scope, completed, started
        case labelID = "label_id"
    }
}

/// One weekly sample; `date` is a UTC calendar day, the last one is today.
public struct ProjectProgressPoint: Codable, Hashable, Sendable {
    public var date: String
    public var scope: Int
    public var started: Int
    public var completed: Int

    public init(date: String, scope: Int, started: Int, completed: Int) {
        self.date = date
        self.scope = scope
        self.started = started
        self.completed = completed
    }
}

public struct ProjectProgressForecast: Codable, Hashable, Sendable {
    /// The calendar day the remaining scope is done at the recent pace.
    public var completionDate: String
    public var weeklyVelocity: Double

    public init(completionDate: String, weeklyVelocity: Double) {
        self.completionDate = completionDate
        self.weeklyVelocity = weeklyVelocity
    }

    enum CodingKeys: String, CodingKey {
        case completionDate = "completion_date"
        case weeklyVelocity = "weekly_velocity"
    }
}

public struct ProjectProgressDetail: Codable, Hashable, Sendable {
    public var progress: ProjectProgress
    public var byAssignee: [ProjectProgressAssignee]
    public var byLabel: [ProjectProgressLabel]
    public var history: [ProjectProgressPoint]
    /// Nil until there is a week of history and a positive completion rate.
    public var forecast: ProjectProgressForecast?

    public init(
        progress: ProjectProgress, byAssignee: [ProjectProgressAssignee] = [], byLabel: [ProjectProgressLabel] = [],
        history: [ProjectProgressPoint] = [], forecast: ProjectProgressForecast? = nil
    ) {
        self.progress = progress
        self.byAssignee = byAssignee
        self.byLabel = byLabel
        self.history = history
        self.forecast = forecast
    }

    enum CodingKeys: String, CodingKey {
        case progress, history, forecast
        case byAssignee = "by_assignee"
        case byLabel = "by_label"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        progress = try c.decodeIfPresent(ProjectProgress.self, forKey: .progress) ?? ProjectProgress(scope: 0, completed: 0)
        byAssignee = try c.decodeIfPresent([ProjectProgressAssignee].self, forKey: .byAssignee) ?? []
        byLabel = try c.decodeIfPresent([ProjectProgressLabel].self, forKey: .byLabel) ?? []
        history = try c.decodeIfPresent([ProjectProgressPoint].self, forKey: .history) ?? []
        forecast = try c.decodeIfPresent(ProjectProgressForecast.self, forKey: .forecast)
    }
}

// MARK: - Activity (`GET /api/projects/{id}/activity`)

/// One activity on an issue in the project, with the issue it happened on.
public struct ProjectActivityEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var issueID: String
    public var issueIdentifier: String
    public var issueTitle: String
    public var issueStatus: IssueStatus
    public var actorType: ActorType
    public var actorID: String
    public var action: String
    public var details: [String: JSONValue]
    public var createdAt: Date

    public init(
        id: String, issueID: String, issueIdentifier: String, issueTitle: String, issueStatus: IssueStatus,
        actorType: ActorType, actorID: String, action: String, details: [String: JSONValue] = [:], createdAt: Date
    ) {
        self.id = id
        self.issueID = issueID
        self.issueIdentifier = issueIdentifier
        self.issueTitle = issueTitle
        self.issueStatus = issueStatus
        self.actorType = actorType
        self.actorID = actorID
        self.action = action
        self.details = details
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, action, details
        case issueID = "issue_id"
        case issueIdentifier = "issue_identifier"
        case issueTitle = "issue_title"
        case issueStatus = "issue_status"
        case actorType = "actor_type"
        case actorID = "actor_id"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        issueID = try c.decode(String.self, forKey: .issueID)
        issueIdentifier = try c.decodeIfPresent(String.self, forKey: .issueIdentifier) ?? ""
        issueTitle = try c.decodeIfPresent(String.self, forKey: .issueTitle) ?? ""
        issueStatus = try c.decodeIfPresent(IssueStatus.self, forKey: .issueStatus) ?? .todo
        actorType = try c.decodeIfPresent(ActorType.self, forKey: .actorType) ?? .system
        actorID = try c.decodeIfPresent(String.self, forKey: .actorID) ?? ""
        action = try c.decodeIfPresent(String.self, forKey: .action) ?? ""
        details = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .details)) ?? [:]
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }
}

public struct ProjectActivityPage: Codable, Sendable {
    public var entries: [ProjectActivityEntry]
    /// Reads the next older page; nil on the last one.
    public var nextCursor: String?

    public init(entries: [ProjectActivityEntry], nextCursor: String? = nil) {
        self.entries = entries
        self.nextCursor = nextCursor
    }

    enum CodingKeys: String, CodingKey {
        case entries
        case nextCursor = "next_cursor"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = try c.decodeIfPresent([ProjectActivityEntry].self, forKey: .entries) ?? []
        nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

// MARK: - Members of a private project

public struct ProjectMember: Codable, Hashable, Sendable, Identifiable {
    public var userID: String
    public var name: String
    public var email: String
    public var avatarURL: String?

    public var id: String { userID }

    public init(userID: String, name: String, email: String, avatarURL: String? = nil) {
        self.userID = userID
        self.name = name
        self.email = email
        self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case name, email
        case userID = "user_id"
        case avatarURL = "avatar_url"
    }
}

public struct ProjectMemberList: Codable, Sendable {
    public var members: [ProjectMember]
    /// Who manages a private project's access besides owners and admins; nil for workspace projects.
    public var managerID: String?

    public init(members: [ProjectMember], managerID: String? = nil) {
        self.members = members
        self.managerID = managerID
    }

    enum CodingKeys: String, CodingKey {
        case members
        case managerID = "manager_id"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        members = try c.decodeIfPresent([ProjectMember].self, forKey: .members) ?? []
        managerID = try c.decodeIfPresent(String.self, forKey: .managerID)
    }
}

/// `POST /api/projects/{id}/archive` also says which autopilots it paused.
public struct ArchiveProjectResponse: Decodable, Sendable {
    public var project: Project
    public var pausedAutopilotIDs: [String]

    enum CodingKeys: String, CodingKey {
        case pausedAutopilotIDs = "paused_autopilot_ids"
    }

    public init(from decoder: any Decoder) throws {
        project = try Project(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pausedAutopilotIDs = try c.decodeIfPresent([String].self, forKey: .pausedAutopilotIDs) ?? []
    }
}

// MARK: - Writes

public struct CreateProjectRequest: Encodable, Sendable {
    public var title: String
    public var description: String?
    public var icon: String?
    public var status: ProjectStatus
    public var priority: IssuePriority
    /// A member or an agent.
    public var lead: ActorRef?
    public var startDate: String?
    public var dueDate: String?
    public var visibility: ProjectVisibility
    /// Seeds a private project's members; the creator is always added.
    public var memberIDs: [String]
    /// Attached in the same transaction as the project.
    public var resources: [CreateProjectResourceRequest]
    /// The workflow to start with; nil (or the Default workflow) uses Default.
    public var workflowID: String?

    public init(
        title: String, description: String? = nil, icon: String? = nil, status: ProjectStatus = .planned,
        priority: IssuePriority = .none, lead: ActorRef? = nil, startDate: String? = nil, dueDate: String? = nil,
        visibility: ProjectVisibility = .workspace, memberIDs: [String] = [], resources: [CreateProjectResourceRequest] = [],
        workflowID: String? = nil
    ) {
        self.title = title
        self.description = description
        self.icon = icon
        self.status = status
        self.priority = priority
        self.lead = lead
        self.startDate = startDate
        self.dueDate = dueDate
        self.visibility = visibility
        self.memberIDs = memberIDs
        self.resources = resources
        self.workflowID = workflowID
    }

    enum CodingKeys: String, CodingKey {
        case title, description, icon, status, priority, visibility, resources
        case workflowID = "workflow_id"
        case leadType = "lead_type"
        case leadID = "lead_id"
        case startDate = "start_date"
        case dueDate = "due_date"
        case memberIDs = "member_ids"
    }

    /// Like the web client: optional fields are omitted when empty, and
    /// visibility and members only go out for a private project.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(description.flatMap { $0.isEmpty ? nil : $0 }, forKey: .description)
        try c.encodeIfPresent(icon.flatMap { $0.isEmpty ? nil : $0 }, forKey: .icon)
        try c.encode(status, forKey: .status)
        try c.encode(priority, forKey: .priority)
        if let lead {
            try c.encode(lead.type, forKey: .leadType)
            try c.encode(lead.id, forKey: .leadID)
        }
        try c.encodeIfPresent(startDate, forKey: .startDate)
        try c.encodeIfPresent(dueDate, forKey: .dueDate)
        if visibility == .private {
            try c.encode(visibility, forKey: .visibility)
            try c.encode(memberIDs, forKey: .memberIDs)
        }
        if !resources.isEmpty { try c.encode(resources, forKey: .resources) }
        try c.encodeIfPresent(workflowID.flatMap { $0.isEmpty ? nil : $0 }, forKey: .workflowID)
    }
}

/// `PUT /api/projects/{id}`. Unset fields stay as they are; `.clear` sends null.
public struct UpdateProjectRequest: Encodable, Sendable {
    public var title: String?
    public var description: FieldUpdate<String> = .unchanged
    public var icon: FieldUpdate<String> = .unchanged
    public var status: ProjectStatus?
    public var priority: IssuePriority?
    public var lead: FieldUpdate<ActorRef> = .unchanged
    public var startDate: FieldUpdate<String> = .unchanged
    public var dueDate: FieldUpdate<String> = .unchanged
    public var visibility: ProjectVisibility?
    /// Members to add to a project that is or becomes private.
    public var memberIDs: [String]?

    public init(title: String? = nil, status: ProjectStatus? = nil, priority: IssuePriority? = nil) {
        self.title = title
        self.status = status
        self.priority = priority
    }

    public var isEmpty: Bool {
        guard title == nil, status == nil, priority == nil, visibility == nil, memberIDs == nil else { return false }
        return ![description, icon, startDate, dueDate].contains { $0.isChange } && !lead.isChange
    }

    enum CodingKeys: String, CodingKey {
        case title, description, icon, status, priority, visibility
        case leadType = "lead_type"
        case leadID = "lead_id"
        case startDate = "start_date"
        case dueDate = "due_date"
        case memberIDs = "member_ids"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(title, forKey: .title)
        try description.encode(into: &c, forKey: .description)
        try icon.encode(into: &c, forKey: .icon)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(priority, forKey: .priority)
        switch lead {
        case .unchanged: break
        case .clear:
            try c.encodeNil(forKey: .leadType)
            try c.encodeNil(forKey: .leadID)
        case .set(let ref):
            try c.encode(ref.type, forKey: .leadType)
            try c.encode(ref.id, forKey: .leadID)
        }
        try startDate.encode(into: &c, forKey: .startDate)
        try dueDate.encode(into: &c, forKey: .dueDate)
        try c.encodeIfPresent(visibility, forKey: .visibility)
        try c.encodeIfPresent(memberIDs, forKey: .memberIDs)
    }
}
