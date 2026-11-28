import Foundation

public struct ChatRole: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let user: ChatRole = "user"
    public static let assistant: ChatRole = "assistant"
}

public struct ChatLastMessage: Codable, Hashable, Sendable {
    public var content: String
    public var role: ChatRole
    public var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case content, role
        case createdAt = "created_at"
    }
}

public struct ChatSession: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var agentID: String
    public var title: String
    public var status: String
    public var hasUnread: Bool
    public var unreadCount: Int?
    public var lastMessage: ChatLastMessage?
    public var pinned: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, workspaceID: String, agentID: String, title: String, status: String = "active",
        hasUnread: Bool = false, unreadCount: Int? = nil, lastMessage: ChatLastMessage? = nil, pinned: Bool = false,
        createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.agentID = agentID
        self.title = title
        self.status = status
        self.hasUnread = hasUnread
        self.unreadCount = unreadCount
        self.lastMessage = lastMessage
        self.pinned = pinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, status, pinned
        case workspaceID = "workspace_id"
        case agentID = "agent_id"
        case hasUnread = "has_unread"
        case unreadCount = "unread_count"
        case lastMessage = "last_message"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        agentID = try c.decode(String.self, forKey: .agentID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
        hasUnread = try c.decodeIfPresent(Bool.self, forKey: .hasUnread) ?? false
        unreadCount = try c.decodeIfPresent(Int.self, forKey: .unreadCount)
        lastMessage = try c.decodeIfPresent(ChatLastMessage.self, forKey: .lastMessage)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }
}

public struct ChatMessage: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var chatSessionID: String
    public var role: ChatRole
    public var content: String
    public var taskID: String?
    public var createdAt: Date
    public var attachments: [Attachment]
    public var failureReason: String?
    public var elapsedMilliseconds: Int?
    /// Follow-up suggestions the agent offered with this reply.
    public var quickActions: [ChatQuickAction]

    public init(
        id: String, chatSessionID: String, role: ChatRole, content: String, taskID: String? = nil, createdAt: Date,
        attachments: [Attachment] = [], failureReason: String? = nil, elapsedMilliseconds: Int? = nil,
        quickActions: [ChatQuickAction] = []
    ) {
        self.id = id
        self.chatSessionID = chatSessionID
        self.role = role
        self.content = content
        self.taskID = taskID
        self.createdAt = createdAt
        self.attachments = attachments
        self.failureReason = failureReason
        self.elapsedMilliseconds = elapsedMilliseconds
        self.quickActions = quickActions
    }

    enum CodingKeys: String, CodingKey {
        case id, role, content, attachments
        case quickActions = "quick_actions"
        case chatSessionID = "chat_session_id"
        case taskID = "task_id"
        case createdAt = "created_at"
        case failureReason = "failure_reason"
        case elapsedMilliseconds = "elapsed_ms"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        chatSessionID = try c.decodeIfPresent(String.self, forKey: .chatSessionID) ?? ""
        role = try c.decode(ChatRole.self, forKey: .role)
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        taskID = try c.decodeIfPresent(String.self, forKey: .taskID)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        attachments = try c.decodeIfPresent([Attachment].self, forKey: .attachments) ?? []
        failureReason = try c.decodeIfPresent(String.self, forKey: .failureReason)
        elapsedMilliseconds = try c.decodeIfPresent(Int.self, forKey: .elapsedMilliseconds)
        // Additive data: a malformed suggestion must not hide the reply.
        quickActions = (try? c.decodeIfPresent([ChatQuickAction].self, forKey: .quickActions)) ?? []
    }
}

public struct SendChatMessageResponse: Codable, Sendable {
    public var messageID: String
    public var taskID: String
    /// Accepted behind another in-flight turn of the same session.
    public var queued: Bool?
    /// Folded into the running turn instead of starting a new one.
    public var steered: Bool?
    /// The server accepts follow-up sends while a turn runs.
    public var supportsQueue: Bool?
    public var createdAt: Date?
    public var attachmentIDs: [String]?

    public init(
        messageID: String, taskID: String, queued: Bool? = nil, steered: Bool? = nil, supportsQueue: Bool? = nil,
        createdAt: Date? = nil, attachmentIDs: [String]? = nil
    ) {
        self.messageID = messageID
        self.taskID = taskID
        self.queued = queued
        self.steered = steered
        self.supportsQueue = supportsQueue
        self.createdAt = createdAt
        self.attachmentIDs = attachmentIDs
    }

    enum CodingKeys: String, CodingKey {
        case queued, steered
        case messageID = "message_id"
        case taskID = "task_id"
        case supportsQueue = "supports_queue"
        case createdAt = "created_at"
        case attachmentIDs = "attachment_ids"
    }
}

/// A follow-up the agent suggests after a reply; tapping it sends `prompt`.
public struct ChatQuickAction: Codable, Hashable, Sendable {
    public var label: String
    public var prompt: String
    public var primary: Bool

    public init(label: String, prompt: String, primary: Bool = false) {
        self.label = label
        self.prompt = prompt
        self.primary = primary
    }

    enum CodingKeys: String, CodingKey {
        case label, prompt, primary
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decode(String.self, forKey: .label)
        prompt = try c.decode(String.self, forKey: .prompt)
        primary = (try? c.decodeIfPresent(Bool.self, forKey: .primary)) ?? false
    }
}

/// `GET /api/chat/sessions/{id}/pending-task`: the turn the agent is working
/// on (if any) and the follow-ups queued behind it. An idle session answers `{}`.
public struct ChatPendingTask: Codable, Hashable, Sendable {
    public struct QueuedTask: Codable, Hashable, Sendable, Identifiable {
        public var taskID: String
        public var status: TaskStatus
        public var createdAt: Date?
        public var messageID: String?
        public var content: String?

        public var id: String { taskID }

        public init(taskID: String, status: TaskStatus = .queued, createdAt: Date? = nil, messageID: String? = nil, content: String? = nil)
        {
            self.taskID = taskID
            self.status = status
            self.createdAt = createdAt
            self.messageID = messageID
            self.content = content
        }

        enum CodingKeys: String, CodingKey {
            case status, content
            case taskID = "task_id"
            case createdAt = "created_at"
            case messageID = "message_id"
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taskID = try c.decode(String.self, forKey: .taskID)
            status = (try? c.decodeIfPresent(TaskStatus.self, forKey: .status)) ?? .queued
            createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
            messageID = try? c.decodeIfPresent(String.self, forKey: .messageID)
            content = try? c.decodeIfPresent(String.self, forKey: .content)
        }
    }

    public var taskID: String?
    public var status: TaskStatus?
    public var createdAt: Date?
    /// The server accepts sends while this turn runs (older servers don't).
    public var supportsQueue: Bool
    /// A send now would join the running turn ("steer") rather than queue. `nil` on older servers.
    public var canSupplement: Bool?
    public var queuedTasks: [QueuedTask]

    public init(
        taskID: String? = nil, status: TaskStatus? = nil, createdAt: Date? = nil, supportsQueue: Bool = false,
        canSupplement: Bool? = nil, queuedTasks: [QueuedTask] = []
    ) {
        self.taskID = taskID
        self.status = status
        self.createdAt = createdAt
        self.supportsQueue = supportsQueue
        self.canSupplement = canSupplement
        self.queuedTasks = queuedTasks
    }

    /// Nothing running or queued.
    public static let idle = ChatPendingTask()

    public var isWorking: Bool { taskID != nil }

    enum CodingKeys: String, CodingKey {
        case status
        case taskID = "task_id"
        case createdAt = "created_at"
        case supportsQueue = "supports_queue"
        case canSupplement = "can_supplement"
        case queuedTasks = "queued_tasks"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskID = (try? c.decodeIfPresent(String.self, forKey: .taskID)).flatMap { $0.isEmpty ? nil : $0 }
        status = try? c.decodeIfPresent(TaskStatus.self, forKey: .status)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        supportsQueue = (try? c.decodeIfPresent(Bool.self, forKey: .supportsQueue)) ?? false
        canSupplement = try? c.decodeIfPresent(Bool.self, forKey: .canSupplement)
        // A malformed queue row is dropped without losing the rest.
        let rows = (try? c.decodeIfPresent([JSONValue].self, forKey: .queuedTasks)) ?? []
        queuedTasks = rows.compactMap { row in
            guard let data = try? JSONEncoder().encode(row) else { return nil }
            return try? JSONDecoder.multica.decode(QueuedTask.self, from: data)
        }
    }
}
