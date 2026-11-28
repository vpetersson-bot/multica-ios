import Foundation

// The workspace usage dashboard's rollups (`/{slug}/usage` on web). Cost is
// computed on the client from `UsageRow.estimatedCost`, like the web app.

extension APIClient {
    public func dashboardUsageDaily(days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [UsageRow] {
        try await get("/api/dashboard/usage/daily", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func dashboardUsageByAgent(days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [UsageRow] {
        try await get("/api/dashboard/usage/by-agent", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func dashboardAgentRunTime(days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [RunTimeRow] {
        try await get("/api/dashboard/agent-runtime", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func dashboardRunTimeDaily(days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [RunTimeRow] {
        try await get("/api/dashboard/runtime/daily", query: Self.windowQuery(days: days, timeZone: timeZone))
    }

    public func dashboardFailuresByAgent(days: Int, timeZone: String = TimeZone.current.identifier) async throws -> [FailureRow] {
        try await get("/api/dashboard/failures/by-agent", query: Self.windowQuery(days: days, timeZone: timeZone))
    }
}
