import Foundation

/// What an agent is doing, as the server reports it.
public struct AgentStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let idle: AgentStatus = "idle"
    public static let working: AgentStatus = "working"
    public static let blocked: AgentStatus = "blocked"
    public static let error: AgentStatus = "error"
    public static let offline: AgentStatus = "offline"
}

/// Who may invoke an agent: only its owner, or the grants in `invocationTargets`.
public struct AgentPermissionMode: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let `private`: AgentPermissionMode = "private"
    public static let publicTo: AgentPermissionMode = "public_to"
}

/// One invocation grant. `targetID` is nil for the whole workspace.
public struct AgentInvocationTarget: Codable, Hashable, Sendable {
    public var targetType: String
    public var targetID: String?

    public init(targetType: String, targetID: String? = nil) {
        self.targetType = targetType
        self.targetID = targetID
    }

    public static let workspace = AgentInvocationTarget(targetType: "workspace")
    public static func member(_ userID: String) -> AgentInvocationTarget { .init(targetType: "member", targetID: userID) }

    enum CodingKeys: String, CodingKey {
        case targetType = "target_type"
        case targetID = "target_id"
    }
}

/// The skill summary embedded in an agent payload.
public struct AgentSkillSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    /// Older servers omit it; that means enabled.
    public var enabled: Bool

    public init(id: String, name: String, description: String = "", enabled: Bool = true) {
        self.id = id
        self.name = name
        self.description = description
        self.enabled = enabled
    }

    enum CodingKeys: String, CodingKey { case id, name, description, enabled }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

/// An agent: its profile, configuration and runtime binding.
public struct Agent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var name: String
    public var description: String
    public var avatarURL: String?
    /// Empty when the agent lost its runtime and needs a new one before it can run.
    public var runtimeID: String
    public var runtimeAvailability: String?
    public var archivedAt: Date?
    public var instructions: String
    public var ownerID: String?
    public var status: AgentStatus
    public var runtimeMode: String?
    public var model: String
    public var thinkingLevel: String
    public var customArgs: [String]
    public var hasCustomEnv: Bool
    public var customEnvKeyCount: Int
    public var visibility: String?
    public var permissionMode: AgentPermissionMode
    public var invocationTargets: [AgentInvocationTarget]
    public var maxConcurrentTasks: Int?
    public var skills: [AgentSkillSummary]
    public var systemKey: String?
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: String, workspaceID: String, name: String, description: String = "", avatarURL: String? = nil,
        runtimeID: String = "", runtimeAvailability: String? = nil, archivedAt: Date? = nil, instructions: String = "",
        ownerID: String? = nil, status: AgentStatus = .idle, runtimeMode: String? = nil, model: String = "",
        thinkingLevel: String = "", customArgs: [String] = [], hasCustomEnv: Bool = false, customEnvKeyCount: Int = 0,
        visibility: String? = nil, permissionMode: AgentPermissionMode = .private, invocationTargets: [AgentInvocationTarget] = [],
        maxConcurrentTasks: Int? = nil, skills: [AgentSkillSummary] = [], systemKey: String? = nil, createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.name = name
        self.description = description
        self.avatarURL = avatarURL
        self.runtimeID = runtimeID
        self.runtimeAvailability = runtimeAvailability
        self.archivedAt = archivedAt
        self.instructions = instructions
        self.ownerID = ownerID
        self.status = status
        self.runtimeMode = runtimeMode
        self.model = model
        self.thinkingLevel = thinkingLevel
        self.customArgs = customArgs
        self.hasCustomEnv = hasCustomEnv
        self.customEnvKeyCount = customEnvKeyCount
        self.visibility = visibility
        self.permissionMode = permissionMode
        self.invocationTargets = invocationTargets
        self.maxConcurrentTasks = maxConcurrentTasks
        self.skills = skills
        self.systemKey = systemKey
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var isArchived: Bool { archivedAt != nil }

    /// False when the agent has no runtime; a bound-but-offline runtime still counts as bound.
    public var isRuntimeBound: Bool { !runtimeID.isEmpty }

    /// Invocable by every workspace member.
    public var isWorkspaceWide: Bool {
        permissionMode == .publicTo && invocationTargets.contains { $0.targetType == "workspace" }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, instructions, status, model, visibility, skills
        case workspaceID = "workspace_id"
        case avatarURL = "avatar_url"
        case runtimeID = "runtime_id"
        case runtimeAvailability = "runtime_availability"
        case archivedAt = "archived_at"
        case ownerID = "owner_id"
        case runtimeMode = "runtime_mode"
        case thinkingLevel = "thinking_level"
        case customArgs = "custom_args"
        case hasCustomEnv = "has_custom_env"
        case customEnvKeyCount = "custom_env_key_count"
        case permissionMode = "permission_mode"
        case invocationTargets = "invocation_targets"
        case maxConcurrentTasks = "max_concurrent_tasks"
        case systemKey = "system_key"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        runtimeID = try c.decodeIfPresent(String.self, forKey: .runtimeID) ?? ""
        runtimeAvailability = try c.decodeIfPresent(String.self, forKey: .runtimeAvailability)
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        instructions = try c.decodeIfPresent(String.self, forKey: .instructions) ?? ""
        ownerID = try c.decodeIfPresent(String.self, forKey: .ownerID)
        status = try c.decodeIfPresent(AgentStatus.self, forKey: .status) ?? .idle
        runtimeMode = try c.decodeIfPresent(String.self, forKey: .runtimeMode)
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        thinkingLevel = try c.decodeIfPresent(String.self, forKey: .thinkingLevel) ?? ""
        customArgs = try c.decodeIfPresent([String].self, forKey: .customArgs) ?? []
        hasCustomEnv = try c.decodeIfPresent(Bool.self, forKey: .hasCustomEnv) ?? false
        customEnvKeyCount = try c.decodeIfPresent(Int.self, forKey: .customEnvKeyCount) ?? 0
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility)
        // Older servers only send `visibility`; map it the way the server does.
        permissionMode =
            try c.decodeIfPresent(AgentPermissionMode.self, forKey: .permissionMode)
            ?? (visibility == "workspace" ? .publicTo : .private)
        invocationTargets =
            try c.decodeIfPresent([AgentInvocationTarget].self, forKey: .invocationTargets)
            ?? (visibility == "workspace" ? [.workspace] : [])
        maxConcurrentTasks = try c.decodeIfPresent(Int.self, forKey: .maxConcurrentTasks)
        skills = try c.decodeIfPresent([AgentSkillSummary].self, forKey: .skills) ?? []
        systemKey = try c.decodeIfPresent(String.self, forKey: .systemKey)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

/// How a squad routes work: through its leader, or straight to members.
public struct SquadHandoffMode: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let leader: SquadHandoffMode = "leader"
    public static let direct: SquadHandoffMode = "direct"
}

public struct Squad: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var avatarURL: String?
    public var description: String
    public var instructions: String
    /// The agent that receives the squad's work and routes it.
    public var leaderID: String
    public var creatorID: String
    public var memberCount: Int?
    public var handoffMode: SquadHandoffMode
    public var archivedAt: Date?
    public var createdAt: Date?

    public init(
        id: String, name: String, avatarURL: String? = nil, description: String = "", instructions: String = "",
        leaderID: String = "", creatorID: String = "", memberCount: Int? = nil, handoffMode: SquadHandoffMode = .leader,
        archivedAt: Date? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.description = description
        self.instructions = instructions
        self.leaderID = leaderID
        self.creatorID = creatorID
        self.memberCount = memberCount
        self.handoffMode = handoffMode
        self.archivedAt = archivedAt
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, instructions
        case avatarURL = "avatar_url"
        case leaderID = "leader_id"
        case creatorID = "creator_id"
        case memberCount = "member_count"
        case handoffMode = "handoff_mode"
        case archivedAt = "archived_at"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        instructions = try c.decodeIfPresent(String.self, forKey: .instructions) ?? ""
        leaderID = try c.decodeIfPresent(String.self, forKey: .leaderID) ?? ""
        creatorID = try c.decodeIfPresent(String.self, forKey: .creatorID) ?? ""
        memberCount = try c.decodeIfPresent(Int.self, forKey: .memberCount)
        handoffMode = try c.decodeIfPresent(SquadHandoffMode.self, forKey: .handoffMode) ?? .leader
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}
