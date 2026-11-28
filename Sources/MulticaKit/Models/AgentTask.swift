import Foundation

/// Where an agent run is in its lifecycle. The server adds states over time
/// (`waiting_local_directory` arrived later than the rest), so it stays open.
public struct TaskStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let queued: TaskStatus = "queued"
    public static let deferred: TaskStatus = "deferred"
    public static let dispatched: TaskStatus = "dispatched"
    public static let waitingLocalDirectory: TaskStatus = "waiting_local_directory"
    public static let running: TaskStatus = "running"
    public static let completed: TaskStatus = "completed"
    public static let failed: TaskStatus = "failed"
    public static let cancelled: TaskStatus = "cancelled"

    /// Still holds or waits for an agent, and so can be cancelled. Matches the
    /// web execution log's "active" filter.
    public var isActive: Bool {
        self == .queued || self == .dispatched || self == .waitingLocalDirectory || self == .running
    }

    /// Finished one way or another.
    public var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }

    /// Whether the run has started producing a transcript. Queued and parked
    /// runs have nothing to show yet, like on web.
    public var hasTranscript: Bool { self != .queued && self != .waitingLocalDirectory && self != .deferred }
}

/// One agent run (`AgentTask` on the server): an issue assignment, a comment
/// trigger, a chat turn or an autopilot run.
public struct AgentTask: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var agentID: String
    public var runtimeID: String
    public var issueID: String
    public var status: TaskStatus
    public var priority: Int
    public var dispatchedAt: Date?
    public var startedAt: Date?
    public var completedAt: Date?
    public var error: String?
    public var failureReason: String?
    public var createdAt: Date?
    public var chatSessionID: String?
    public var autopilotRunID: String?
    public var parentTaskID: String?
    public var attempt: Int?
    public var triggerCommentID: String?
    public var triggerSummary: String?
    public var kind: String?
    public var transcriptPurgedAt: Date?
    /// `task-supplement-v1` when the run's agent can read messages added mid-turn.
    public var supplementCapability: String?
    /// Whether this member may add a message to the running turn right now.
    public var canSupplement: Bool?

    public init(
        id: String, agentID: String, issueID: String = "", status: TaskStatus, runtimeID: String = "", priority: Int = 0,
        dispatchedAt: Date? = nil, startedAt: Date? = nil, completedAt: Date? = nil, error: String? = nil,
        failureReason: String? = nil, createdAt: Date? = nil, chatSessionID: String? = nil, autopilotRunID: String? = nil,
        parentTaskID: String? = nil, attempt: Int? = nil, triggerCommentID: String? = nil, triggerSummary: String? = nil,
        kind: String? = nil, transcriptPurgedAt: Date? = nil, supplementCapability: String? = nil,
        canSupplement: Bool? = nil
    ) {
        self.id = id
        self.agentID = agentID
        self.runtimeID = runtimeID
        self.issueID = issueID
        self.status = status
        self.priority = priority
        self.dispatchedAt = dispatchedAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.error = error
        self.failureReason = failureReason
        self.createdAt = createdAt
        self.chatSessionID = chatSessionID
        self.autopilotRunID = autopilotRunID
        self.parentTaskID = parentTaskID
        self.attempt = attempt
        self.triggerCommentID = triggerCommentID
        self.triggerSummary = triggerSummary
        self.kind = kind
        self.transcriptPurgedAt = transcriptPurgedAt
        self.supplementCapability = supplementCapability
        self.canSupplement = canSupplement
    }

    enum CodingKeys: String, CodingKey {
        case id, status, priority, error, attempt, kind
        case agentID = "agent_id"
        case runtimeID = "runtime_id"
        case issueID = "issue_id"
        case dispatchedAt = "dispatched_at"
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case failureReason = "failure_reason"
        case createdAt = "created_at"
        case chatSessionID = "chat_session_id"
        case autopilotRunID = "autopilot_run_id"
        case parentTaskID = "parent_task_id"
        case triggerCommentID = "trigger_comment_id"
        case triggerSummary = "trigger_summary"
        case transcriptPurgedAt = "transcript_purged_at"
        case supplementCapability = "supplement_capability"
        case canSupplement = "can_supplement"
    }

    /// Lenient like the web schema: only `id` is required, and a malformed
    /// optional field degrades to "absent" instead of failing the whole list.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        agentID = (try? c.decodeIfPresent(String.self, forKey: .agentID)) ?? ""
        runtimeID = (try? c.decodeIfPresent(String.self, forKey: .runtimeID)) ?? ""
        issueID = (try? c.decodeIfPresent(String.self, forKey: .issueID)) ?? ""
        status = (try? c.decodeIfPresent(TaskStatus.self, forKey: .status)) ?? .cancelled
        priority = (try? c.decodeIfPresent(Int.self, forKey: .priority)) ?? 0
        dispatchedAt = try? c.decodeIfPresent(Date.self, forKey: .dispatchedAt)
        startedAt = try? c.decodeIfPresent(Date.self, forKey: .startedAt)
        completedAt = try? c.decodeIfPresent(Date.self, forKey: .completedAt)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        failureReason = try? c.decodeIfPresent(String.self, forKey: .failureReason)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        chatSessionID = try? c.decodeIfPresent(String.self, forKey: .chatSessionID)
        autopilotRunID = try? c.decodeIfPresent(String.self, forKey: .autopilotRunID)
        parentTaskID = try? c.decodeIfPresent(String.self, forKey: .parentTaskID)
        attempt = try? c.decodeIfPresent(Int.self, forKey: .attempt)
        triggerCommentID = try? c.decodeIfPresent(String.self, forKey: .triggerCommentID)
        triggerSummary = try? c.decodeIfPresent(String.self, forKey: .triggerSummary)
        kind = try? c.decodeIfPresent(String.self, forKey: .kind)
        transcriptPurgedAt = try? c.decodeIfPresent(Date.self, forKey: .transcriptPurgedAt)
        supplementCapability = try? c.decodeIfPresent(String.self, forKey: .supplementCapability)
        canSupplement = try? c.decodeIfPresent(Bool.self, forKey: .canSupplement)
    }

    /// A running turn that can take a comment mid-run, as the web decides it.
    public var isSteerable: Bool {
        status == .running && supplementCapability == "task-supplement-v1" && canSupplement == true
    }

    /// When the run began working, for elapsed-time displays.
    public var startDate: Date? { startedAt ?? dispatchedAt ?? createdAt }

    /// What started the run, phrased like the web execution log.
    public var triggerDescription: String {
        let isRetry = parentTaskID != nil
        let retryPrefix: String =
            if isRetry, let attempt, attempt > 1 { localized("Retry \(attempt) · ") } else if isRetry { localized("Retry · ") } else { "" }
        if let summary = triggerSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            return retryPrefix + Self.plainText(summary)
        }
        if isRetry {
            if let attempt, attempt > 1 { return localized("Retry \(attempt)") }
            return localized("Retry")
        }
        if autopilotRunID != nil { return localized("Autopilot run") }
        if triggerCommentID != nil { return localized("Comment trigger") }
        if chatSessionID != nil { return localized("Chat reply") }
        return localized("Initial run")
    }

    /// Trigger summaries quote comment Markdown; keep one readable line.
    static func plainText(_ markdown: String) -> String {
        var text = markdown
        // Images and links keep their visible text.
        text = text.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[*_`#>]+"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// `POST /api/tasks/{id}/cancel` answers with the task plus, for a chat turn
/// whose prompt was withdrawn, the message the server removed.
public struct CancelTaskResponse: Decodable, Sendable {
    public struct CancelledChatMessage: Decodable, Sendable, Hashable {
        public var chatSessionID: String
        public var messageID: String
        public var content: String
        /// The prompt never reached the agent; put it back in the composer.
        public var restoreToInput: Bool

        enum CodingKeys: String, CodingKey {
            case content
            case chatSessionID = "chat_session_id"
            case messageID = "message_id"
            case restoreToInput = "restore_to_input"
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            chatSessionID = try c.decode(String.self, forKey: .chatSessionID)
            messageID = try c.decode(String.self, forKey: .messageID)
            content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
            restoreToInput = try c.decodeIfPresent(Bool.self, forKey: .restoreToInput) ?? false
        }
    }

    public var task: AgentTask?
    public var cancelledChatMessage: CancelledChatMessage?

    enum CodingKeys: String, CodingKey {
        case cancelledChatMessage = "cancelled_chat_message"
    }

    public init(from decoder: any Decoder) throws {
        task = try? AgentTask(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cancelledChatMessage = try? c.decodeIfPresent(CancelledChatMessage.self, forKey: .cancelledChatMessage)
    }
}
