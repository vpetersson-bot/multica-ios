import Foundation

/// The web app's permission rules for Team resources (packages/core/permissions),
/// which mirror the server's gates. Guests are denied every write.
public struct TeamPermissions: Sendable, Equatable {
    public var userID: String
    public var role: MemberRole?

    public init(userID: String, role: MemberRole?) {
        self.userID = userID
        self.role = role
    }

    private var isGuest: Bool { role == .guest }
    private var isAdmin: Bool { role?.canAdminister == true }

    /// Create agents, squads and skills.
    public var canCreate: Bool { role != nil && !isGuest }

    /// Edit, archive and restore an agent, and manage its skills and env.
    public func canEdit(_ agent: Agent) -> Bool {
        guard !isGuest else { return false }
        return isAdmin || (agent.ownerID != nil && agent.ownerID == userID)
    }

    /// Assign, mention or chat with an agent. Workspace admins do not bypass a private agent.
    public func canInvoke(_ agent: Agent) -> Bool {
        guard !isGuest else { return false }
        if agent.ownerID == userID { return true }
        if agent.permissionMode == .private { return false }
        if agent.invocationTargets.contains(where: { $0.targetType == "workspace" }) { return role != nil }
        return agent.invocationTargets.contains { $0.targetType == "member" && $0.targetID == userID }
    }

    public func canEdit(_ skill: SkillSummary) -> Bool {
        guard !isGuest else { return false }
        return isAdmin || (skill.createdBy != nil && skill.createdBy == userID)
    }

    /// Edit, delete and change the roster of a squad.
    public func canManage(_ squad: Squad) -> Bool {
        guard !isGuest else { return false }
        return isAdmin || (!squad.creatorID.isEmpty && squad.creatorID == userID)
    }

    public func canDelete(_ runtime: AgentRuntime) -> Bool {
        guard !isGuest else { return false }
        return isAdmin || (runtime.ownerID != nil && runtime.ownerID == userID)
    }

    /// Bind an agent to a runtime: its owner, anyone when public, or a member it is shared with.
    public func canBind(to runtime: AgentRuntime) -> Bool {
        guard !isGuest else { return false }
        return runtime.ownerID == userID || runtime.visibility == "public" || runtime.sharedWith.contains(userID)
    }
}
