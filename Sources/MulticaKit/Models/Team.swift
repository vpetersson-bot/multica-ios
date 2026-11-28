import Foundation

// Agent writes, squads and agent activity, in the web client's wire shapes
// (packages/core/types/agent.ts and squad.ts).

// MARK: - Agent writes

public struct CreateAgentRequest: Encodable, Sendable, Equatable {
    public var name: String
    public var description: String?
    public var instructions: String?
    public var avatarURL: String?
    public var runtimeID: String
    public var customArgs: [String]?
    public var customEnv: [String: String]?
    public var permissionMode: AgentPermissionMode?
    public var invocationTargets: [AgentInvocationTarget]?
    public var maxConcurrentTasks: Int?
    public var model: String?
    public var skillIDs: [String]?
    public var template: String?

    public init(
        name: String, runtimeID: String, description: String? = nil, instructions: String? = nil, avatarURL: String? = nil,
        customArgs: [String]? = nil, customEnv: [String: String]? = nil, permissionMode: AgentPermissionMode? = nil,
        invocationTargets: [AgentInvocationTarget]? = nil, maxConcurrentTasks: Int? = nil, model: String? = nil,
        skillIDs: [String]? = nil, template: String? = nil
    ) {
        self.name = name
        self.runtimeID = runtimeID
        self.description = description
        self.instructions = instructions
        self.avatarURL = avatarURL
        self.customArgs = customArgs
        self.customEnv = customEnv
        self.permissionMode = permissionMode
        self.invocationTargets = invocationTargets
        self.maxConcurrentTasks = maxConcurrentTasks
        self.model = model
        self.skillIDs = skillIDs
        self.template = template
    }

    enum CodingKeys: String, CodingKey {
        case name, description, instructions, model, template
        case avatarURL = "avatar_url"
        case runtimeID = "runtime_id"
        case customArgs = "custom_args"
        case customEnv = "custom_env"
        case permissionMode = "permission_mode"
        case invocationTargets = "invocation_targets"
        case maxConcurrentTasks = "max_concurrent_tasks"
        case skillIDs = "skill_ids"
    }
}

/// Omitted fields are left unchanged. `custom_env` is not here on purpose:
/// the server rejects it on this route; env goes through `updateAgentEnv`.
public struct UpdateAgentRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var instructions: String?
    public var avatarURL: String?
    public var runtimeID: String?
    public var customArgs: [String]?
    public var permissionMode: AgentPermissionMode?
    public var invocationTargets: [AgentInvocationTarget]?
    public var maxConcurrentTasks: Int?
    public var model: String?
    public var thinkingLevel: String?

    public init(
        name: String? = nil, description: String? = nil, instructions: String? = nil, avatarURL: String? = nil,
        runtimeID: String? = nil, customArgs: [String]? = nil, permissionMode: AgentPermissionMode? = nil,
        invocationTargets: [AgentInvocationTarget]? = nil, maxConcurrentTasks: Int? = nil, model: String? = nil,
        thinkingLevel: String? = nil
    ) {
        self.name = name
        self.description = description
        self.instructions = instructions
        self.avatarURL = avatarURL
        self.runtimeID = runtimeID
        self.customArgs = customArgs
        self.permissionMode = permissionMode
        self.invocationTargets = invocationTargets
        self.maxConcurrentTasks = maxConcurrentTasks
        self.model = model
        self.thinkingLevel = thinkingLevel
    }

    enum CodingKeys: String, CodingKey {
        case name, description, instructions, model
        case avatarURL = "avatar_url"
        case runtimeID = "runtime_id"
        case customArgs = "custom_args"
        case permissionMode = "permission_mode"
        case invocationTargets = "invocation_targets"
        case maxConcurrentTasks = "max_concurrent_tasks"
        case thinkingLevel = "thinking_level"
    }
}

/// The plaintext env map. Reading it is audited server-side.
public struct AgentEnv: Codable, Hashable, Sendable {
    public var agentID: String
    public var customEnv: [String: String]

    public init(agentID: String, customEnv: [String: String]) {
        self.agentID = agentID
        self.customEnv = customEnv
    }

    enum CodingKeys: String, CodingKey {
        case agentID = "agent_id"
        case customEnv = "custom_env"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agentID = try c.decodeIfPresent(String.self, forKey: .agentID) ?? ""
        customEnv = try c.decodeIfPresent([String: String].self, forKey: .customEnv) ?? [:]
    }
}

/// Who may invoke an agent, as the create and edit forms model it.
public enum AgentAccess: String, CaseIterable, Hashable, Sendable {
    /// Only the owner.
    case `private`
    /// Every workspace member.
    case workspace
    /// The owner and the chosen members.
    case members

    public init(agent: Agent) {
        if agent.permissionMode == .private {
            self = .private
        } else if agent.isWorkspaceWide {
            self = .workspace
        } else {
            self = .members
        }
    }

    /// The `permission_mode` and grants the server expects for this choice.
    public func wire(memberIDs: [String]) -> (AgentPermissionMode, [AgentInvocationTarget]) {
        switch self {
        case .private: (.private, [])
        case .workspace: (.publicTo, [.workspace])
        case .members: (.publicTo, memberIDs.map(AgentInvocationTarget.member))
        }
    }
}

// MARK: - Agent activity

/// One day of finished runs for one agent (`GET /api/agent-activity-30d`).
/// The server only sends days with runs.
public struct AgentActivityBucket: Codable, Hashable, Sendable {
    public var agentID: String
    public var bucketAt: Date
    public var taskCount: Int
    public var failedCount: Int
    public var completedCount: Int
    public var cancelledCount: Int

    public init(agentID: String, bucketAt: Date, taskCount: Int, failedCount: Int = 0, completedCount: Int? = nil, cancelledCount: Int = 0)
    {
        self.agentID = agentID
        self.bucketAt = bucketAt
        self.taskCount = taskCount
        self.failedCount = failedCount
        self.completedCount = completedCount ?? (taskCount - failedCount - cancelledCount)
        self.cancelledCount = cancelledCount
    }

    enum CodingKeys: String, CodingKey {
        case agentID = "agent_id"
        case bucketAt = "bucket_at"
        case taskCount = "task_count"
        case failedCount = "failed_count"
        case completedCount = "completed_count"
        case cancelledCount = "cancelled_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agentID = try c.decode(String.self, forKey: .agentID)
        bucketAt = try c.decode(Date.self, forKey: .bucketAt)
        taskCount = try c.decodeIfPresent(Int.self, forKey: .taskCount) ?? 0
        failedCount = try c.decodeIfPresent(Int.self, forKey: .failedCount) ?? 0
        cancelledCount = try c.decodeIfPresent(Int.self, forKey: .cancelledCount) ?? 0
        completedCount = try c.decodeIfPresent(Int.self, forKey: .completedCount) ?? max(0, taskCount - failedCount - cancelledCount)
    }
}

public struct AgentRunCount: Codable, Hashable, Sendable {
    public var agentID: String
    public var runCount: Int

    public init(agentID: String, runCount: Int) {
        self.agentID = agentID
        self.runCount = runCount
    }

    enum CodingKeys: String, CodingKey {
        case agentID = "agent_id"
        case runCount = "run_count"
    }
}

// MARK: - Squads

public struct SquadMember: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var squadID: String
    /// `agent` or `member`.
    public var memberType: ActorType
    public var memberID: String
    public var role: String

    public init(id: String, squadID: String, memberType: ActorType, memberID: String, role: String = "") {
        self.id = id
        self.squadID = squadID
        self.memberType = memberType
        self.memberID = memberID
        self.role = role
    }

    public var actor: ActorRef { ActorRef(type: memberType, id: memberID) }

    enum CodingKeys: String, CodingKey {
        case id, role
        case squadID = "squad_id"
        case memberType = "member_type"
        case memberID = "member_id"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        squadID = try c.decodeIfPresent(String.self, forKey: .squadID) ?? ""
        memberType = try c.decode(ActorType.self, forKey: .memberType)
        memberID = try c.decode(String.self, forKey: .memberID)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
    }
}

/// A member's live state inside a squad.
public struct SquadMemberStatus: Codable, Hashable, Sendable {
    public struct ActiveIssue: Codable, Hashable, Sendable, Identifiable {
        public var issueID: String
        public var identifier: String
        public var title: String

        public var id: String { issueID }

        enum CodingKeys: String, CodingKey {
            case identifier, title
            case issueID = "issue_id"
        }
    }

    public var memberType: ActorType
    public var memberID: String
    /// `working`, `idle`, `offline`, `unstable` or `archived`; nil when unknown.
    public var status: String?
    public var activeIssues: [ActiveIssue]
    public var lastActiveAt: Date?

    enum CodingKeys: String, CodingKey {
        case status
        case memberType = "member_type"
        case memberID = "member_id"
        case activeIssues = "active_issues"
        case lastActiveAt = "last_active_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        memberType = try c.decode(ActorType.self, forKey: .memberType)
        memberID = try c.decode(String.self, forKey: .memberID)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        activeIssues = try c.decodeIfPresent([ActiveIssue].self, forKey: .activeIssues) ?? []
        lastActiveAt = try c.decodeIfPresent(Date.self, forKey: .lastActiveAt)
    }
}

struct SquadMemberStatusList: Decodable, Sendable {
    var members: [SquadMemberStatus]
}

public struct CreateSquadRequest: Encodable, Sendable, Equatable {
    public var name: String
    public var description: String?
    public var leaderID: String

    public init(name: String, leaderID: String, description: String? = nil) {
        self.name = name
        self.leaderID = leaderID
        self.description = description
    }

    enum CodingKeys: String, CodingKey {
        case name, description
        case leaderID = "leader_id"
    }
}

public struct UpdateSquadRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var instructions: String?
    public var leaderID: String?
    public var handoffMode: SquadHandoffMode?

    public init(
        name: String? = nil, description: String? = nil, instructions: String? = nil, leaderID: String? = nil,
        handoffMode: SquadHandoffMode? = nil
    ) {
        self.name = name
        self.description = description
        self.instructions = instructions
        self.leaderID = leaderID
        self.handoffMode = handoffMode
    }

    enum CodingKeys: String, CodingKey {
        case name, description, instructions
        case leaderID = "leader_id"
        case handoffMode = "handoff_mode"
    }
}

// MARK: - AI-assisted agent creation

/// A creation conversation: a chat session with the workspace's builder agent.
public struct AgentBuilderSession: Codable, Hashable, Sendable {
    public var sessionID: String
    public var builderAgentID: String
    public var runtimeID: String

    public init(sessionID: String, builderAgentID: String, runtimeID: String) {
        self.sessionID = sessionID
        self.builderAgentID = builderAgentID
        self.runtimeID = runtimeID
    }

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case builderAgentID = "builder_agent_id"
        case runtimeID = "runtime_id"
    }
}

/// The configuration a creation conversation is converging on. The builder
/// agent proposes it in an `<agent_draft>` JSON block; the person can edit it
/// before creating the agent.
public struct AgentDraft: Hashable, Sendable {
    public var name = ""
    public var description = ""
    public var instructions = ""
    public var model = ""
    public var skillIDs: [String] = []
    public var access: AgentAccess = .workspace
    public var memberIDs: [String] = []

    public init() {}

    /// The newest draft in a builder reply, or nil when the reply has none or it isn't valid JSON.
    /// Unknown skills and members are dropped, like on web.
    public func merging(reply content: String, validSkillIDs: Set<String>, validMemberIDs: Set<String>) -> AgentDraft? {
        guard let payload = Self.payload(in: content) else { return nil }
        var draft = self
        if case .string(let value) = payload["name"] { draft.name = value }
        if case .string(let value) = payload["description"] { draft.description = value }
        if case .string(let value) = payload["instructions"] { draft.instructions = value }
        if case .string(let value) = payload["model"] { draft.model = value }
        if case .array(let ids) = payload["skill_ids"] {
            draft.skillIDs = ids.compactMap { if case .string(let id) = $0, validSkillIDs.contains(id) { id } else { nil } }
        }
        if case .string(let scope) = payload["permission_scope"], let access = AgentAccess(rawValue: scope) { draft.access = access }
        if case .array(let ids) = payload["member_ids"] {
            draft.memberIDs = ids.compactMap { if case .string(let id) = $0, validMemberIDs.contains(id) { id } else { nil } }
        }
        return draft
    }

    /// The reply with its draft block removed, for display.
    public static func strippingDraft(from content: String) -> String {
        var text = content
        while let start = text.range(of: "<agent_draft>") {
            if let end = text.range(of: "</agent_draft>", range: start.upperBound..<text.endIndex) {
                text.removeSubrange(start.lowerBound..<end.upperBound)
            } else {
                text.removeSubrange(start.lowerBound..<text.endIndex)
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func payload(in content: String) -> [String: JSONValue]? {
        guard let start = content.range(of: "<agent_draft>"),
            let end = content.range(of: "</agent_draft>", range: start.upperBound..<content.endIndex)
        else { return nil }
        let raw = String(content[start.upperBound..<end.lowerBound])
        for candidate in [raw, escapingControlCharactersInStrings(raw)] {
            if let value = try? JSONDecoder().decode(JSONValue.self, from: Data(candidate.utf8)), case .object(let object) = value {
                return object
            }
        }
        return nil
    }

    /// Models often put raw newlines inside JSON strings; escape them so the block still parses.
    static func escapingControlCharactersInStrings(_ value: String) -> String {
        var result = ""
        var inString = false
        var escaped = false
        for character in value {
            if !inString {
                result.append(character)
                if character == "\"" { inString = true }
                continue
            }
            if escaped {
                result.append(character)
                escaped = false
                continue
            }
            switch character {
            case "\\":
                result.append(character)
                escaped = true
            case "\"":
                result.append(character)
                inString = false
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        return result
    }

    /// The wire form of one builder turn: the request plus everything the
    /// builder may pick from, after the `MULTICA_AGENT_BUILDER_INPUT` marker.
    public func builderInput(
        request: String, runtime: AgentRuntime?, skills: [SkillSummary], members: [Member]
    ) -> String {
        func string(_ value: String) -> JSONValue { .string(value) }
        let payload: JSONValue = .object([
            "user_request": string(request),
            "current_draft": .object([
                "name": string(name), "description": string(description), "instructions": string(instructions),
                "conversation_starters": .array([]), "model": string(model), "skill_ids": .array(skillIDs.map(string)),
                "permission_scope": string(access.rawValue), "member_ids": .array(memberIDs.map(string)),
            ]),
            "selected_runtime": runtime.map {
                .object(["id": string($0.id), "name": string($0.name), "provider": string($0.provider)])
            } ?? .null,
            "available_runtime_models": .null,
            "available_workspace_skills": .array(
                skills.map { .object(["id": string($0.id), "name": string($0.name), "description": string($0.description)]) }),
            "available_workspace_members": .array(members.map { .object(["id": string($0.userID), "name": string($0.name)]) }),
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = (try? encoder.encode(payload)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return Self.builderInputPrefix + json
    }

    public static let builderInputPrefix = "MULTICA_AGENT_BUILDER_INPUT\n"

    /// What the person typed, from a builder turn's wire form.
    public static func decodeBuilderInput(_ content: String) -> String {
        guard content.hasPrefix(builderInputPrefix) else { return content }
        let json = Data(content.dropFirst(builderInputPrefix.count).utf8)
        if let value = try? JSONDecoder().decode(JSONValue.self, from: json), case .object(let object) = value,
            case .string(let request) = object["user_request"]
        {
            return request
        }
        return content
    }

    /// The create request for this draft on a runtime.
    public func createRequest(runtimeID: String) -> CreateAgentRequest {
        let (mode, targets) = access.wire(memberIDs: memberIDs)
        func nonEmpty(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return CreateAgentRequest(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), runtimeID: runtimeID, description: nonEmpty(description),
            instructions: nonEmpty(instructions), permissionMode: mode, invocationTargets: targets, model: nonEmpty(model),
            skillIDs: skillIDs.isEmpty ? nil : skillIDs)
    }
}
