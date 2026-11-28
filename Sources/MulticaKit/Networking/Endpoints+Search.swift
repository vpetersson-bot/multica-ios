import Foundation

extension APIClient {
    /// Ranked issue search over titles, descriptions and comments.
    public func searchIssueHits(_ text: String, limit: Int = 20, includeClosed: Bool = true) async throws -> [IssueSearchHit] {
        var query = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "limit", value: String(limit))]
        if includeClosed { query.append(URLQueryItem(name: "include_closed", value: "true")) }
        let response: IssueSearchHitsResponse = try await get("/api/issues/search", query: query)
        return response.issues
    }

    /// Ranked project search; includes closed and archived projects like the web palette.
    public func searchProjects(_ text: String, limit: Int = 10, includeClosed: Bool = true, includeArchived: Bool = true)
        async throws -> [ProjectSearchHit]
    {
        var query = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "limit", value: String(limit))]
        if includeClosed { query.append(URLQueryItem(name: "include_closed", value: "true")) }
        if includeArchived { query.append(URLQueryItem(name: "include_archived", value: "true")) }
        let response: ProjectSearchResponse = try await get("/api/projects/search", query: query)
        return response.projects
    }
}
