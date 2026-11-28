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

    public init(
        id: String, chatSessionID: String, role: ChatRole, content: String, taskID: String? = nil, createdAt: Date,
        attachments: [Attachment] = [], failureReason: String? = nil, elapsedMilliseconds: Int? = nil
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
    }

    enum CodingKeys: String, CodingKey {
        case id, role, content, attachments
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
    }
}

public struct SendChatMessageResponse: Codable, Sendable {
    public var messageID: String
    public var taskID: String
    public var queued: Bool?
    public var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case queued
        case messageID = "message_id"
        case taskID = "task_id"
        case createdAt = "created_at"
    }
}
