import Foundation

extension APIClient {
    /// Saved views on the workspace issues page: the viewer's own and those shared with the workspace.
    public func savedIssueViews() async throws -> [SavedIssueView] {
        try await get("/api/issue-views", query: [URLQueryItem(name: "scope_type", value: "workspace")])
    }

    public func createSavedIssueView(_ body: CreateIssueViewRequest) async throws -> SavedIssueView {
        try await post("/api/issue-views", body: body)
    }

    public func updateSavedIssueView(id: String, _ body: UpdateIssueViewRequest) async throws -> SavedIssueView {
        try await patch("/api/issue-views/\(id)", body: body)
    }

    public func deleteSavedIssueView(id: String) async throws {
        try await perform("DELETE", "/api/issue-views/\(id)")
    }
}
