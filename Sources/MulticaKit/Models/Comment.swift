import Foundation

public struct CommentType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let comment: CommentType = "comment"
    public static let statusChange: CommentType = "status_change"
    public static let progressUpdate: CommentType = "progress_update"
    public static let system: CommentType = "system"
}

public struct Reaction: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var commentID: String?
    public var actorType: ActorType
    public var actorID: String
    public var emoji: String

    public init(id: String, commentID: String? = nil, actorType: ActorType, actorID: String, emoji: String) {
        self.id = id
        self.commentID = commentID
        self.actorType = actorType
        self.actorID = actorID
        self.emoji = emoji
    }

    enum CodingKeys: String, CodingKey {
        case id, emoji
        case commentID = "comment_id"
        case actorType = "actor_type"
        case actorID = "actor_id"
    }
}

public struct Comment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var issueID: String
    public var authorType: ActorType
    public var authorID: String
    public var content: String
    public var type: CommentType
    public var parentID: String?
    public var reactions: [Reaction]
    public var attachments: [Attachment]
    public var createdAt: Date
    public var updatedAt: Date?
    public var resolvedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, content, type, reactions, attachments
        case issueID = "issue_id"
        case authorType = "author_type"
        case authorID = "author_id"
        case parentID = "parent_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case resolvedAt = "resolved_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        issueID = try c.decodeIfPresent(String.self, forKey: .issueID) ?? ""
        authorType = try c.decodeIfPresent(ActorType.self, forKey: .authorType) ?? .system
        authorID = try c.decodeIfPresent(String.self, forKey: .authorID) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        type = try c.decodeIfPresent(CommentType.self, forKey: .type) ?? .comment
        parentID = try c.decodeIfPresent(String.self, forKey: .parentID)
        reactions = try c.decodeIfPresent([Reaction].self, forKey: .reactions) ?? []
        attachments = try c.decodeIfPresent([Attachment].self, forKey: .attachments) ?? []
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        resolvedAt = try c.decodeIfPresent(Date.self, forKey: .resolvedAt)
    }
}

public struct CreateCommentRequest: Encodable, Sendable {
    public var content: String
    public var type: CommentType
    public var parentID: String?
    public var attachmentIDs: [String]?
    /// Running turns to add this comment to instead of starting a new run.
    public var steerTaskIDs: [String]?

    public init(
        content: String, type: CommentType = .comment, parentID: String? = nil, attachmentIDs: [String]? = nil,
        steerTaskIDs: [String]? = nil
    ) {
        self.content = content
        self.type = type
        self.parentID = parentID
        self.attachmentIDs = attachmentIDs
        self.steerTaskIDs = steerTaskIDs
    }

    enum CodingKeys: String, CodingKey {
        case content, type
        case parentID = "parent_id"
        case attachmentIDs = "attachment_ids"
        case steerTaskIDs = "steer_task_ids"
    }
}

/// One row of `GET /api/issues/{id}/timeline`: either an activity record or a comment.
public struct TimelineEntry: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case activity
        case comment
    }

    public var kind: Kind
    public var id: String
    public var actorType: ActorType
    public var actorID: String
    public var actorName: String?
    public var actorAvatarURL: String?
    public var createdAt: Date
    public var action: String?
    public var details: [String: JSONValue]
    public var content: String?
    public var parentID: String?
    public var commentType: CommentType?
    public var reactions: [Reaction]
    public var attachments: [Attachment]
    public var resolvedAt: Date?
    /// A comment deleted while it still had replies: kept, empty, so the replies keep their parent.
    public var isDeleted: Bool = false
    /// Running turns this comment was added to, and whether each has read it.
    public var supplements: [CommentSupplementReceipt] = []

    public init(
        kind: Kind, id: String, actorType: ActorType, actorID: String, actorName: String? = nil,
        actorAvatarURL: String? = nil, createdAt: Date, action: String? = nil, details: [String: JSONValue] = [:],
        content: String? = nil, parentID: String? = nil, commentType: CommentType? = nil,
        reactions: [Reaction] = [], attachments: [Attachment] = [], resolvedAt: Date? = nil
    ) {
        self.kind = kind
        self.id = id
        self.actorType = actorType
        self.actorID = actorID
        self.actorName = actorName
        self.actorAvatarURL = actorAvatarURL
        self.createdAt = createdAt
        self.action = action
        self.details = details
        self.content = content
        self.parentID = parentID
        self.commentType = commentType
        self.reactions = reactions
        self.attachments = attachments
        self.resolvedAt = resolvedAt
    }

    enum CodingKeys: String, CodingKey {
        case kind = "type"
        case id, action, details, content, reactions, attachments
        case actorType = "actor_type"
        case actorID = "actor_id"
        case actorName = "actor_name"
        case actorAvatarURL = "actor_avatar_url"
        case createdAt = "created_at"
        case parentID = "parent_id"
        case commentType = "comment_type"
        case resolvedAt = "resolved_at"
        case isDeleted = "deleted"
        case supplements
    }

    private enum DeletionKeys: String, CodingKey {
        case deletedAt = "deleted_at"
    }

    /// Servers that predate multi-run steering send one receipt in these fields.
    private enum LegacySupplementKeys: String, CodingKey {
        case taskID = "supplement_task_id"
        case status = "supplement_status"
        case failureReason = "supplement_failure_reason"
        case deliveredAt = "supplement_delivered_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        id = try c.decode(String.self, forKey: .id)
        actorType = try c.decodeIfPresent(ActorType.self, forKey: .actorType) ?? .system
        actorID = try c.decodeIfPresent(String.self, forKey: .actorID) ?? ""
        actorName = try c.decodeIfPresent(String.self, forKey: .actorName)
        actorAvatarURL = try c.decodeIfPresent(String.self, forKey: .actorAvatarURL)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        details = try c.decodeIfPresent([String: JSONValue].self, forKey: .details) ?? [:]
        content = try c.decodeIfPresent(String.self, forKey: .content)
        parentID = try c.decodeIfPresent(String.self, forKey: .parentID)
        commentType = try c.decodeIfPresent(CommentType.self, forKey: .commentType)
        reactions = try c.decodeIfPresent([Reaction].self, forKey: .reactions) ?? []
        attachments = try c.decodeIfPresent([Attachment].self, forKey: .attachments) ?? []
        resolvedAt = try c.decodeIfPresent(Date.self, forKey: .resolvedAt)
        // Servers mark the placeholder with `deleted_at`; some builds also send `deleted`.
        let deletedAt = try decoder.container(keyedBy: DeletionKeys.self).decodeIfPresent(String.self, forKey: .deletedAt)
        let deletedFlag = try c.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        isDeleted = deletedFlag || deletedAt != nil
        let receipts = (try? c.decodeIfPresent([CommentSupplementReceipt].self, forKey: .supplements)) ?? nil
        if let receipts, !receipts.isEmpty {
            supplements = receipts
        } else {
            let legacy = try decoder.container(keyedBy: LegacySupplementKeys.self)
            if let taskID = try? legacy.decodeIfPresent(String.self, forKey: .taskID),
                let status = try? legacy.decodeIfPresent(SupplementStatus.self, forKey: .status)
            {
                supplements = [
                    CommentSupplementReceipt(
                        taskID: taskID, status: status,
                        failureReason: try? legacy.decodeIfPresent(String.self, forKey: .failureReason),
                        deliveredAt: try? legacy.decodeIfPresent(Date.self, forKey: .deliveredAt))
                ]
            }
        }
    }
}

public struct SupplementStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let pending: SupplementStatus = "pending"
    public static let delivering: SupplementStatus = "delivering"
    public static let delivered: SupplementStatus = "delivered"
    public static let failed: SupplementStatus = "failed"
}

/// One running turn a comment was added to, and whether the agent has read it.
public struct CommentSupplementReceipt: Codable, Hashable, Sendable {
    public var taskID: String
    public var agentID: String?
    public var status: SupplementStatus
    public var failureReason: String?
    public var deliveredAt: Date?

    public init(
        taskID: String, agentID: String? = nil, status: SupplementStatus, failureReason: String? = nil,
        deliveredAt: Date? = nil
    ) {
        self.taskID = taskID
        self.agentID = agentID
        self.status = status
        self.failureReason = failureReason
        self.deliveredAt = deliveredAt
    }

    enum CodingKeys: String, CodingKey {
        case status
        case taskID = "task_id"
        case agentID = "agent_id"
        case failureReason = "failure_reason"
        case deliveredAt = "delivered_at"
    }

    /// Still on its way into the turn.
    public var isInFlight: Bool { status == .pending || status == .delivering }

    /// The web's receipt line, e.g. "Read by Claude".
    public func label(agentName name: String) -> String {
        switch status {
        case .delivered: localized("Read by \(name)")
        case .failed: localized("\(name) didn't get it")
        default: localized("Waiting for \(name) to read it")
        }
    }
}

/// Which running turns a new comment joins by default, as on the web: a
/// top-level comment joins turns that no thread started (assignment runs); a
/// reply joins the turns its own thread started. Only turns that can take
/// input mid-run qualify, and a comment with files never does.
public enum RunSteering {
    public static func defaultTargets(
        active: [AgentTask], threadCommentIDs: Set<String>?, hasAttachments: Bool
    ) -> [AgentTask] {
        guard !hasAttachments else { return [] }
        return active.filter { task in
            guard task.isSteerable else { return false }
            if let threadCommentIDs {
                return task.triggerCommentID.map(threadCommentIDs.contains) ?? false
            }
            return task.triggerCommentID == nil
        }
    }
}
