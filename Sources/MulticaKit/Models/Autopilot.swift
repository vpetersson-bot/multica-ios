import Foundation

public struct AutopilotStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let active: AutopilotStatus = "active"
    public static let paused: AutopilotStatus = "paused"
    public static let archived: AutopilotStatus = "archived"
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
    public var executionMode: String
    public var triggerKinds: [String]
    public var lastRunAt: Date?
    public var nextRunAt: Date?
    public var lastRunStatus: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, title: String, description: String? = nil, projectID: String? = nil, assigneeType: ActorType = .agent,
        assigneeID: String, status: AutopilotStatus = .active, pauseReason: String? = nil, executionMode: String = "create_issue",
        triggerKinds: [String] = [], lastRunAt: Date? = nil, nextRunAt: Date? = nil, lastRunStatus: String? = nil,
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
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var assignee: ActorRef { ActorRef(type: assigneeType, id: assigneeID) }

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
        executionMode = try c.decodeIfPresent(String.self, forKey: .executionMode) ?? "create_issue"
        triggerKinds = try c.decodeIfPresent([String].self, forKey: .triggerKinds) ?? []
        lastRunAt = try c.decodeIfPresent(Date.self, forKey: .lastRunAt)
        nextRunAt = try c.decodeIfPresent(Date.self, forKey: .nextRunAt)
        lastRunStatus = try c.decodeIfPresent(String.self, forKey: .lastRunStatus)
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
