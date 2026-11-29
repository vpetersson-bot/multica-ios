import Foundation

public struct ProjectStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let planned: ProjectStatus = "planned"
    public static let inProgress: ProjectStatus = "in_progress"
    public static let paused: ProjectStatus = "paused"
    public static let completed: ProjectStatus = "completed"
    public static let cancelled: ProjectStatus = "cancelled"

    public static let allCases: [ProjectStatus] = [.planned, .inProgress, .paused, .completed, .cancelled]
}

/// Issue-count progress. Scope leaves out cancelled issues; started issues
/// count toward scope but add nothing to `percent`.
public struct ProjectProgress: Codable, Hashable, Sendable {
    public var scope: Int
    public var completed: Int
    public var started: Int
    public var unstarted: Int
    public var cancelled: Int
    /// completed / scope, rounded down; 0 when scope is 0.
    public var percent: Int

    public init(scope: Int, completed: Int, started: Int = 0, unstarted: Int? = nil, cancelled: Int = 0, percent: Int? = nil) {
        self.scope = scope
        self.completed = completed
        self.started = started
        self.unstarted = unstarted ?? max(0, scope - completed - started)
        self.cancelled = cancelled
        self.percent = percent ?? (scope > 0 ? completed * 100 / scope : 0)
    }

    enum CodingKeys: String, CodingKey {
        case scope, completed, started, unstarted, cancelled, percent
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            scope: try c.decodeIfPresent(Int.self, forKey: .scope) ?? 0,
            completed: try c.decodeIfPresent(Int.self, forKey: .completed) ?? 0,
            started: try c.decodeIfPresent(Int.self, forKey: .started) ?? 0,
            unstarted: try c.decodeIfPresent(Int.self, forKey: .unstarted),
            cancelled: try c.decodeIfPresent(Int.self, forKey: .cancelled) ?? 0,
            percent: try c.decodeIfPresent(Int.self, forKey: .percent))
    }
}

public struct Project: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var title: String
    public var description: String?
    public var icon: String?
    public var status: ProjectStatus
    public var priority: IssuePriority
    public var leadType: ActorType?
    public var leadID: String?
    public var startDate: String?
    public var dueDate: String?
    public var issueCount: Int
    public var doneCount: Int
    public var progress: ProjectProgress?
    public var archivedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var visibility: ProjectVisibility = .workspace
    /// Null when the creator is unknown (older servers).
    public var creatorType: ActorType?
    public var creatorID: String?
    public var archivedByType: ActorType?
    public var archivedByID: String?
    public var resourceCount: Int = 0
    /// The later of the project's own last edit and its issues' latest activity.
    public var lastActivityAt: Date?
    /// The workflow the project uses; nil for the workspace Default workflow.
    public var workflowID: String?

    public init(
        id: String, workspaceID: String, title: String, description: String? = nil, icon: String? = nil,
        status: ProjectStatus = .planned, priority: IssuePriority = .none, leadType: ActorType? = nil,
        leadID: String? = nil, startDate: String? = nil, dueDate: String? = nil, issueCount: Int = 0,
        doneCount: Int = 0, progress: ProjectProgress? = nil, archivedAt: Date? = nil, createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.title = title
        self.description = description
        self.icon = icon
        self.status = status
        self.priority = priority
        self.leadType = leadType
        self.leadID = leadID
        self.startDate = startDate
        self.dueDate = dueDate
        self.issueCount = issueCount
        self.doneCount = doneCount
        self.progress = progress
        self.archivedAt = archivedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Completion as a fraction in 0...1, preferring the server's `progress` block.
    public var completion: Double {
        if let progress { return Double(progress.percent) / 100 }
        guard issueCount > 0 else { return 0 }
        return Double(doneCount) / Double(issueCount)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, icon, status, priority, progress
        case workspaceID = "workspace_id"
        case leadType = "lead_type"
        case leadID = "lead_id"
        case startDate = "start_date"
        case dueDate = "due_date"
        case issueCount = "issue_count"
        case doneCount = "done_count"
        case archivedAt = "archived_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case visibility
        case creatorType = "creator_type"
        case creatorID = "creator_id"
        case archivedByType = "archived_by_type"
        case archivedByID = "archived_by_id"
        case resourceCount = "resource_count"
        case lastActivityAt = "last_activity_at"
        case workflowID = "workflow_id"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        status = try c.decodeIfPresent(ProjectStatus.self, forKey: .status) ?? .planned
        priority = try c.decodeIfPresent(IssuePriority.self, forKey: .priority) ?? .none
        leadType = try c.decodeIfPresent(ActorType.self, forKey: .leadType)
        leadID = try c.decodeIfPresent(String.self, forKey: .leadID)
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate)
        issueCount = try c.decodeIfPresent(Int.self, forKey: .issueCount) ?? 0
        doneCount = try c.decodeIfPresent(Int.self, forKey: .doneCount) ?? 0
        progress = try c.decodeIfPresent(ProjectProgress.self, forKey: .progress)
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        visibility = try c.decodeIfPresent(ProjectVisibility.self, forKey: .visibility) ?? .workspace
        creatorType = try c.decodeIfPresent(ActorType.self, forKey: .creatorType)
        creatorID = try c.decodeIfPresent(String.self, forKey: .creatorID)
        archivedByType = try c.decodeIfPresent(ActorType.self, forKey: .archivedByType)
        archivedByID = try c.decodeIfPresent(String.self, forKey: .archivedByID)
        resourceCount = try c.decodeIfPresent(Int.self, forKey: .resourceCount) ?? 0
        lastActivityAt = try c.decodeIfPresent(Date.self, forKey: .lastActivityAt)
        workflowID = try c.decodeIfPresent(String.self, forKey: .workflowID).flatMap { $0.isEmpty ? nil : $0 }
    }
}

public struct ProjectList: Codable, Sendable {
    public var projects: [Project]
    public var total: Int
}
