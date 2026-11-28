import Foundation

// Project writes, insights, members, subscription and resources, as the web
// client calls them (packages/core/api/client.ts).

extension APIClient {
    private struct UserIDsBody: Codable, Sendable {
        var user_ids: [String]
    }

    private struct SubscriptionResponse: Decodable, Sendable {
        var subscribed: Bool
    }

    public func createProject(_ body: CreateProjectRequest) async throws -> Project { try await post("/api/projects", body: body) }

    public func updateProject(id: String, _ body: UpdateProjectRequest) async throws -> Project {
        try await put("/api/projects/\(id)", body: body)
    }

    public func deleteProject(id: String) async throws { try await perform("DELETE", "/api/projects/\(id)") }

    /// Hides the project from lists and pickers and pauses the autopilots that file into it.
    public func archiveProject(id: String) async throws -> ArchiveProjectResponse { try await post("/api/projects/\(id)/archive") }

    /// Paused autopilots stay paused.
    public func restoreProject(id: String) async throws -> Project { try await post("/api/projects/\(id)/restore") }

    /// Progress, breakdowns, weekly history and the forecast, computed by the server.
    public func projectProgress(id: String) async throws -> ProjectProgressDetail { try await get("/api/projects/\(id)/progress") }

    /// Activity on the project's issues, newest first, a page at a time.
    public func projectActivity(id: String, before cursor: String? = nil, limit: Int = 30) async throws -> ProjectActivityPage {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let cursor { query.insert(URLQueryItem(name: "before", value: cursor), at: 0) }
        return try await get("/api/projects/\(id)/activity", query: query)
    }

    public func projectMembers(id: String) async throws -> ProjectMemberList { try await get("/api/projects/\(id)/members") }

    @discardableResult
    public func addProjectMembers(id: String, userIDs: [String]) async throws -> ProjectMemberList {
        try await post("/api/projects/\(id)/members", body: UserIDsBody(user_ids: userIDs))
    }

    public func removeProjectMember(id: String, userID: String) async throws {
        try await perform("DELETE", "/api/projects/\(id)/members/\(userID)")
    }

    public func projectSubscription(id: String) async throws -> Bool {
        let response: SubscriptionResponse = try await get("/api/projects/\(id)/subscription")
        return response.subscribed
    }

    /// Subscribes (`PUT`) or unsubscribes (`DELETE`); answers with the new state.
    public func setProjectSubscription(id: String, subscribed: Bool) async throws -> Bool {
        guard subscribed else {
            try await perform("DELETE", "/api/projects/\(id)/subscription")
            return false
        }
        let response: SubscriptionResponse = try await put("/api/projects/\(id)/subscription", body: EmptyBody())
        return response.subscribed
    }

    public func projectResources(id: String) async throws -> [ProjectResource] {
        let list: ProjectResourceList = try await get("/api/projects/\(id)/resources")
        return list.resources
    }

    public func createProjectResource(projectID: String, _ body: CreateProjectResourceRequest) async throws -> ProjectResource {
        try await post("/api/projects/\(projectID)/resources", body: body)
    }

    public func deleteProjectResource(projectID: String, resourceID: String) async throws {
        try await perform("DELETE", "/api/projects/\(projectID)/resources/\(resourceID)")
    }

    /// The workspace's registered runtimes; local ones name the machines folders live on.
    public func runtimes() async throws -> [RuntimeSummary] { try await get("/api/runtimes") }
}
