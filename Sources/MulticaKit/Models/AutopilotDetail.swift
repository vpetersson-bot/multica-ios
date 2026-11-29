import Foundation

public struct AutopilotTriggerKind: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let schedule: AutopilotTriggerKind = "schedule"
    public static let webhook: AutopilotTriggerKind = "webhook"
    public static let api: AutopilotTriggerKind = "api"
}

/// What starts an autopilot: a cron schedule, a webhook URL, or the API.
public struct AutopilotTrigger: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var autopilotID: String
    public var kind: AutopilotTriggerKind
    public var enabled: Bool
    /// May carry a `TZ=<zone> ` prefix; `timezone` holds the zone either way.
    public var cronExpression: String?
    public var timezone: String?
    public var nextRunAt: Date?
    public var webhookPath: String?
    /// Only sent when the server knows its public URL; otherwise the app
    /// resolves `webhookPath` against the server address.
    public var webhookURL: String?
    public var label: String?
    /// Which events a webhook trigger accepts; empty accepts every event.
    public var eventFilters: [WebhookEventFilter]
    public var lastFiredAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, autopilotID: String, kind: AutopilotTriggerKind, enabled: Bool = true, cronExpression: String? = nil,
        timezone: String? = nil, nextRunAt: Date? = nil, webhookPath: String? = nil, webhookURL: String? = nil,
        label: String? = nil, eventFilters: [WebhookEventFilter] = [], lastFiredAt: Date? = nil, createdAt: Date = .distantPast,
        updatedAt: Date = .distantPast
    ) {
        self.id = id
        self.autopilotID = autopilotID
        self.kind = kind
        self.enabled = enabled
        self.cronExpression = cronExpression
        self.timezone = timezone
        self.nextRunAt = nextRunAt
        self.webhookPath = webhookPath
        self.webhookURL = webhookURL
        self.label = label
        self.eventFilters = eventFilters
        self.lastFiredAt = lastFiredAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Number of event filters; zero accepts every event.
    public var eventFilterCount: Int { eventFilters.count }

    /// The structured schedule, when this is a schedule trigger.
    public var schedule: AutopilotSchedule? {
        guard kind == .schedule, let cronExpression else { return nil }
        return AutopilotSchedule(cron: cronExpression, timezone: timezone)
    }

    /// The URL to send webhooks to, resolved for self-hosted servers.
    public func webhookAddress(on server: ServerConfiguration) -> URL? {
        if let webhookURL, let url = URL(string: webhookURL), url.scheme != nil { return url }
        return server.resolve(webhookPath)
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, enabled, timezone, label
        case autopilotID = "autopilot_id"
        case cronExpression = "cron_expression"
        case nextRunAt = "next_run_at"
        case webhookPath = "webhook_path"
        case webhookURL = "webhook_url"
        case webhookToken = "webhook_token"
        case eventFilters = "event_filters"
        case lastFiredAt = "last_fired_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        autopilotID = try c.decodeIfPresent(String.self, forKey: .autopilotID) ?? ""
        kind = try c.decodeIfPresent(AutopilotTriggerKind.self, forKey: .kind) ?? .schedule
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        cronExpression = try c.decodeIfPresent(String.self, forKey: .cronExpression)
        timezone = try c.decodeIfPresent(String.self, forKey: .timezone)
        nextRunAt = try c.decodeIfPresent(Date.self, forKey: .nextRunAt)
        let token = try c.decodeIfPresent(String.self, forKey: .webhookToken)
        // Older servers send only the token; the path is always derived from it.
        webhookPath =
            try c.decodeIfPresent(String.self, forKey: .webhookPath)
            ?? token.map { "/api/webhooks/autopilots/\($0)" }
        webhookURL = try c.decodeIfPresent(String.self, forKey: .webhookURL)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        eventFilters = (try? c.decodeIfPresent([WebhookEventFilter].self, forKey: .eventFilters)) ?? []
        lastFiredAt = try c.decodeIfPresent(Date.self, forKey: .lastFiredAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(autopilotID, forKey: .autopilotID)
        try c.encode(kind, forKey: .kind)
        try c.encode(enabled, forKey: .enabled)
        try c.encodeIfPresent(cronExpression, forKey: .cronExpression)
        try c.encodeIfPresent(timezone, forKey: .timezone)
        try c.encodeIfPresent(nextRunAt, forKey: .nextRunAt)
        try c.encodeIfPresent(webhookPath, forKey: .webhookPath)
        try c.encodeIfPresent(webhookURL, forKey: .webhookURL)
        try c.encodeIfPresent(label, forKey: .label)
        if !eventFilters.isEmpty { try c.encode(eventFilters, forKey: .eventFilters) }
        try c.encodeIfPresent(lastFiredAt, forKey: .lastFiredAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

public struct AutopilotRunStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let issueCreated: AutopilotRunStatus = "issue_created"
    public static let running: AutopilotRunStatus = "running"
    public static let completed: AutopilotRunStatus = "completed"
    public static let failed: AutopilotRunStatus = "failed"
    /// The assignee's runtime was offline when the run was due.
    public static let skipped: AutopilotRunStatus = "skipped"

    public var isFinished: Bool { self == .completed || self == .failed || self == .skipped }
}

/// One firing of an autopilot.
public struct AutopilotRun: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var autopilotID: String
    public var triggerID: String?
    /// `schedule`, `manual`, `webhook` or `api`.
    public var source: String
    public var status: AutopilotRunStatus
    public var issueID: String?
    public var taskID: String?
    public var triggeredAt: Date
    public var completedAt: Date?
    public var failureReason: String?
    public var reasonCode: String?

    public init(
        id: String, autopilotID: String, triggerID: String? = nil, source: String = "manual",
        status: AutopilotRunStatus = .running, issueID: String? = nil, taskID: String? = nil, triggeredAt: Date,
        completedAt: Date? = nil, failureReason: String? = nil, reasonCode: String? = nil
    ) {
        self.id = id
        self.autopilotID = autopilotID
        self.triggerID = triggerID
        self.source = source
        self.status = status
        self.issueID = issueID
        self.taskID = taskID
        self.triggeredAt = triggeredAt
        self.completedAt = completedAt
        self.failureReason = failureReason
        self.reasonCode = reasonCode
    }

    enum CodingKeys: String, CodingKey {
        case id, source, status
        case autopilotID = "autopilot_id"
        case triggerID = "trigger_id"
        case issueID = "issue_id"
        case taskID = "task_id"
        case triggeredAt = "triggered_at"
        case completedAt = "completed_at"
        case failureReason = "failure_reason"
        case reasonCode = "reason_code"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        autopilotID = try c.decodeIfPresent(String.self, forKey: .autopilotID) ?? ""
        triggerID = try c.decodeIfPresent(String.self, forKey: .triggerID)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "manual"
        status = try c.decodeIfPresent(AutopilotRunStatus.self, forKey: .status) ?? .running
        issueID = try c.decodeIfPresent(String.self, forKey: .issueID)
        taskID = try c.decodeIfPresent(String.self, forKey: .taskID)
        triggeredAt =
            try c.decodeIfPresent(Date.self, forKey: .triggeredAt)
            ?? c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        failureReason = try c.decodeIfPresent(String.self, forKey: .failureReason).flatMap { $0.isEmpty ? nil : $0 }
        reasonCode = try c.decodeIfPresent(String.self, forKey: .reasonCode).flatMap { $0.isEmpty ? nil : $0 }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(autopilotID, forKey: .autopilotID)
        try c.encodeIfPresent(triggerID, forKey: .triggerID)
        try c.encode(source, forKey: .source)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(issueID, forKey: .issueID)
        try c.encodeIfPresent(taskID, forKey: .taskID)
        try c.encode(triggeredAt, forKey: .triggeredAt)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        try c.encodeIfPresent(failureReason, forKey: .failureReason)
        try c.encodeIfPresent(reasonCode, forKey: .reasonCode)
    }
}

/// `GET /api/autopilots/{id}`: the autopilot with its triggers and the
/// members granted access to it.
public struct AutopilotDetail: Decodable, Sendable {
    public var autopilot: Autopilot
    public var triggers: [AutopilotTrigger]
    /// Nil on servers that predate access grants.
    public var collaborators: [AutopilotCollaborator]?

    public init(autopilot: Autopilot, triggers: [AutopilotTrigger], collaborators: [AutopilotCollaborator]? = nil) {
        self.autopilot = autopilot
        self.triggers = triggers
        self.collaborators = collaborators
    }

    enum CodingKeys: String, CodingKey { case autopilot, triggers, collaborators }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autopilot = try c.decode(Autopilot.self, forKey: .autopilot)
        triggers = (try? c.decodeIfPresent([AutopilotTrigger].self, forKey: .triggers)) ?? []
        collaborators = try? c.decodeIfPresent([AutopilotCollaborator].self, forKey: .collaborators)
    }
}

public struct AutopilotRunList: Decodable, Sendable {
    public var runs: [AutopilotRun]
    public var total: Int

    enum CodingKeys: String, CodingKey { case runs, total }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runs = (try? c.decodeIfPresent([AutopilotRun].self, forKey: .runs)) ?? []
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? runs.count
    }
}

/// Fields to create or change on an autopilot. Unset fields are left out of
/// the request; `projectID` uses `FieldUpdate` so it can be cleared.
public struct AutopilotDraft: Sendable, Equatable {
    public var title: String
    public var description: String
    public var assignee: ActorRef
    public var executionMode: AutopilotExecutionMode
    public var projectID: String?

    public init(
        title: String = "", description: String = "", assignee: ActorRef, executionMode: AutopilotExecutionMode = .createIssue,
        projectID: String? = nil
    ) {
        self.title = title
        self.description = description
        self.assignee = assignee
        self.executionMode = executionMode
        self.projectID = projectID
    }

    public init(_ autopilot: Autopilot) {
        self.init(
            title: autopilot.title, description: autopilot.description ?? "", assignee: autopilot.assignee,
            executionMode: autopilot.executionMode, projectID: autopilot.projectID)
    }

    public var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isValid: Bool { !trimmedTitle.isEmpty && !assignee.id.isEmpty }
}
