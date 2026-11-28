import Foundation

// Runtimes, their usage and the skills on their machines, as the web runtimes
// pages call them.

extension APIClient {
    /// Every runtime with its full record. `owner: "me"` narrows to the caller's.
    public func agentRuntimes(mine: Bool = false) async throws -> [AgentRuntime] {
        try await get("/api/runtimes", query: mine ? [URLQueryItem(name: "owner", value: "me")] : [])
    }

    public func deleteRuntime(id: String) async throws { try await perform("DELETE", "/api/runtimes/\(id)") }

    /// Daily token usage per model.
    public func runtimeUsage(id: String, days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [UsageRow] {
        try await get("/api/runtimes/\(id)/usage", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func runtimeUsageByAgent(id: String, days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [UsageRow] {
        try await get("/api/runtimes/\(id)/usage/by-agent", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func runtimeUsageByHour(id: String, days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [UsageRow] {
        try await get("/api/runtimes/\(id)/usage/by-hour", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    /// Asks the daemon to list its local skills. Poll `localSkillList` until it settles.
    public func requestLocalSkills(runtimeID: String) async throws -> RuntimeLocalSkillList {
        try await post("/api/runtimes/\(runtimeID)/local-skills")
    }

    public func localSkillList(runtimeID: String, requestID: String) async throws -> RuntimeLocalSkillList {
        try await get("/api/runtimes/\(runtimeID)/local-skills/\(requestID)")
    }

    public func requestLocalSkillImport(runtimeID: String, _ body: RuntimeLocalSkillImportRequest) async throws -> RuntimeLocalSkillImport {
        try await post("/api/runtimes/\(runtimeID)/local-skills/import", body: body)
    }

    public func localSkillImport(runtimeID: String, requestID: String) async throws -> RuntimeLocalSkillImport {
        try await get("/api/runtimes/\(runtimeID)/local-skills/import/\(requestID)")
    }

    static func windowQuery(days: Int, timeZone: String) -> [URLQueryItem] {
        [URLQueryItem(name: "days", value: String(days)), URLQueryItem(name: "tz", value: timeZone)]
    }
}
