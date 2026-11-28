import Foundation

// Agents, squads and agent activity, as the web client calls them
// (packages/core/api/client.ts).

extension APIClient {
    private struct SkillIDsBody: Codable, Sendable {
        var skill_ids: [String]
    }

    private struct EnabledBody: Codable, Sendable {
        var enabled: Bool
    }

    private struct EnvBody: Codable, Sendable {
        var custom_env: [String: String]
    }

    private struct BuilderSessionBody: Codable, Sendable {
        var runtime_id: String
    }

    public func agent(id: String) async throws -> Agent { try await get("/api/agents/\(id)") }

    public func createAgent(_ body: CreateAgentRequest) async throws -> Agent { try await post("/api/agents", body: body) }

    public func updateAgent(id: String, _ body: UpdateAgentRequest) async throws -> Agent { try await put("/api/agents/\(id)", body: body) }

    public func archiveAgent(id: String) async throws -> Agent { try await post("/api/agents/\(id)/archive") }

    public func restoreAgent(id: String) async throws -> Agent { try await post("/api/agents/\(id)/restore") }

    /// Stops every queued and running task of the agent.
    public func cancelAgentTasks(id: String) async throws -> Int {
        struct Response: Decodable, Sendable { var cancelled: Int }
        let response: Response = try await post("/api/agents/\(id)/cancel-tasks")
        return response.cancelled
    }

    /// The plaintext env map. Owner or workspace admin only; every read is audited.
    public func agentEnv(id: String) async throws -> AgentEnv { try await get("/api/agents/\(id)/env") }

    /// Replaces the env map. A value of `****` keeps the stored secret.
    public func updateAgentEnv(id: String, _ env: [String: String]) async throws -> AgentEnv {
        try await put("/api/agents/\(id)/env", body: EnvBody(custom_env: env))
    }

    /// The agent's runs, newest first.
    public func agentTasks(id: String, limit: Int = 50) async throws -> [AgentTask] {
        try await get("/api/agents/\(id)/tasks", query: [URLQueryItem(name: "limit", value: String(limit))])
    }

    public func setAgentSkills(id: String, skillIDs: [String]) async throws {
        try await perform("PUT", "/api/agents/\(id)/skills", body: SkillIDsBody(skill_ids: skillIDs))
    }

    public func setAgentSkillEnabled(agentID: String, skillID: String, enabled: Bool) async throws {
        try await perform("PUT", "/api/agents/\(agentID)/skills/\(skillID)/enabled", body: EnabledBody(enabled: enabled))
    }

    public func removeAgentSkill(agentID: String, skillID: String) async throws {
        try await perform("DELETE", "/api/agents/\(agentID)/skills/\(skillID)")
    }

    /// Finished runs per agent per day over the last 30 days.
    public func agentActivity30d() async throws -> [AgentActivityBucket] { try await get("/api/agent-activity-30d") }

    public func agentRunCounts() async throws -> [AgentRunCount] { try await get("/api/agent-run-counts") }

    /// Starts an AI-assisted creation conversation on a runtime.
    public func createAgentBuilderSession(runtimeID: String) async throws -> AgentBuilderSession {
        try await post("/api/agent-builder/sessions", body: BuilderSessionBody(runtime_id: runtimeID))
    }
}

extension APIClient {
    private struct SquadMemberBody: Codable, Sendable {
        var member_type: String
        var member_id: String
        var role: String?
    }

    public func squad(id: String) async throws -> Squad { try await get("/api/squads/\(id)") }

    public func createSquad(_ body: CreateSquadRequest) async throws -> Squad { try await post("/api/squads", body: body) }

    public func updateSquad(id: String, _ body: UpdateSquadRequest) async throws -> Squad { try await put("/api/squads/\(id)", body: body) }

    public func deleteSquad(id: String) async throws { try await perform("DELETE", "/api/squads/\(id)") }

    public func squadMembers(id: String) async throws -> [SquadMember] { try await get("/api/squads/\(id)/members") }

    @discardableResult
    public func addSquadMember(squadID: String, _ actor: ActorRef, role: String? = nil) async throws -> SquadMember {
        try await post(
            "/api/squads/\(squadID)/members", body: SquadMemberBody(member_type: actor.type.rawValue, member_id: actor.id, role: role))
    }

    public func removeSquadMember(squadID: String, _ actor: ActorRef) async throws {
        try await perform(
            "DELETE", "/api/squads/\(squadID)/members", body: SquadMemberBody(member_type: actor.type.rawValue, member_id: actor.id))
    }

    @discardableResult
    public func updateSquadMemberRole(squadID: String, _ actor: ActorRef, role: String) async throws -> SquadMember {
        try await patch(
            "/api/squads/\(squadID)/members/role", body: SquadMemberBody(member_type: actor.type.rawValue, member_id: actor.id, role: role))
    }

    public func squadMemberStatus(id: String) async throws -> [SquadMemberStatus] {
        let list: SquadMemberStatusList = try await get("/api/squads/\(id)/members/status")
        return list.members
    }
}
