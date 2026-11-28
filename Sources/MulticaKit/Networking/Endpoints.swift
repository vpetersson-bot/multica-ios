import Foundation

// One typed method per REST endpoint the app uses. Paths and bodies follow
// the official web/mobile clients in multica-ai/multica.

// MARK: - Auth & account

public struct LoginResponse: Codable, Sendable {
    public var token: String
    public var user: User
}

public struct RefreshSessionResponse: Codable, Sendable {
    public var token: String?
    public var renewed: Bool?
    public var checkAgainInSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case token, renewed
        case checkAgainInSeconds = "check_again_in_seconds"
    }
}

extension APIClient {
    private struct EmailBody: Codable, Sendable { var email: String }
    private struct VerifyBody: Codable, Sendable { var email: String; var code: String }

    public func sendLoginCode(email: String) async throws {
        try await perform("POST", "/auth/send-code", body: EmailBody(email: email))
    }

    public func verifyLoginCode(email: String, code: String) async throws -> LoginResponse {
        try await post("/auth/verify-code", body: VerifyBody(email: email, code: code))
    }

    /// Asks the server to extend the session if it is inside its renewal
    /// window. The server owns that decision; the app never reads `exp`.
    public func refreshSession() async throws -> RefreshSessionResponse {
        try await post("/api/auth/refresh")
    }

    public func me() async throws -> User { try await get("/api/me") }

    public func updateMe(_ body: UpdateMeRequest) async throws -> User { try await patch("/api/me", body: body) }
}

// MARK: - Workspaces & people

extension APIClient {
    public func workspaces() async throws -> [Workspace] { try await get("/api/workspaces") }

    public func members(workspaceID: String) async throws -> [Member] {
        try await get("/api/workspaces/\(workspaceID)/members")
    }

    public func agents(includeArchived: Bool = false) async throws -> [Agent] {
        try await get("/api/agents", query: includeArchived ? [URLQueryItem(name: "include_archived", value: "true")] : [])
    }

    public func squads() async throws -> [Squad] { try await get("/api/squads") }
}

// MARK: - Inbox

extension APIClient {
    public func inbox() async throws -> [InboxItem] { try await get("/api/inbox") }

    /// Unread counts across every workspace; badges come from here, never from the downloaded list.
    public func inboxUnreadSummary() async throws -> [InboxWorkspaceUnread] { try await get("/api/inbox/unread-summary") }

    public func markInboxRead(id: String) async throws -> InboxItem { try await post("/api/inbox/\(id)/read") }

    public func archiveInbox(id: String) async throws -> InboxItem { try await post("/api/inbox/\(id)/archive") }

    @discardableResult
    public func markAllInboxRead() async throws -> BulkCountResponse { try await post("/api/inbox/mark-all-read") }

    @discardableResult
    public func archiveAllReadInbox() async throws -> BulkCountResponse { try await post("/api/inbox/archive-all-read") }
}

// MARK: - Issues

extension APIClient {
    public func issues(_ query: IssueQuery) async throws -> IssueList {
        try await get("/api/issues", query: query.queryItems)
    }

    public func issue(id: String) async throws -> Issue { try await get("/api/issues/\(id)") }

    public func createIssue(_ body: CreateIssueRequest) async throws -> Issue { try await post("/api/issues", body: body) }

    public func updateIssue(id: String, _ body: UpdateIssueRequest) async throws -> Issue {
        try await put("/api/issues/\(id)", body: body)
    }

    public func deleteIssue(id: String) async throws { try await perform("DELETE", "/api/issues/\(id)") }

    public func issueStatuses() async throws -> IssueStatusList { try await get("/api/issue-statuses") }

    public func labels() async throws -> LabelList { try await get("/api/labels") }

    /// Activity and comments, oldest first. Called without pagination parameters, like the official clients.
    public func timeline(issueID: String) async throws -> [TimelineEntry] {
        try await get("/api/issues/\(issueID)/timeline")
    }

    public func createComment(issueID: String, _ body: CreateCommentRequest) async throws -> Comment {
        try await post("/api/issues/\(issueID)/comments", body: body)
    }

    public func deleteComment(id: String) async throws { try await perform("DELETE", "/api/comments/\(id)") }
}

// MARK: - Projects

extension APIClient {
    public func projects(includeArchived: Bool = false) async throws -> ProjectList {
        try await get("/api/projects", query: includeArchived ? [URLQueryItem(name: "include_archived", value: "true")] : [])
    }

    public func project(id: String) async throws -> Project { try await get("/api/projects/\(id)") }
}

// MARK: - Chat

extension APIClient {
    private struct CreateChatSessionBody: Codable, Sendable {
        var agent_id: String
        var title: String?
    }

    private struct SendChatMessageBody: Codable, Sendable {
        var content: String
        var steer: Bool
        var attachment_ids: [String]?
    }

    public func chatSessions() async throws -> [ChatSession] { try await get("/api/chat/sessions") }

    public func createChatSession(agentID: String, title: String? = nil) async throws -> ChatSession {
        try await post("/api/chat/sessions", body: CreateChatSessionBody(agent_id: agentID, title: title))
    }

    public func chatMessages(sessionID: String) async throws -> [ChatMessage] {
        try await get("/api/chat/sessions/\(sessionID)/messages")
    }

    /// Sends a message. With `queue == false` (the default) a message sent
    /// while the agent is busy steers its running turn, as on web.
    public func sendChatMessage(sessionID: String, content: String, queue: Bool = false, attachmentIDs: [String] = []) async throws
        -> SendChatMessageResponse
    {
        try await post(
            "/api/chat/sessions/\(sessionID)/messages",
            body: SendChatMessageBody(content: content, steer: !queue, attachment_ids: attachmentIDs.isEmpty ? nil : attachmentIDs)
        )
    }

    public func markChatSessionRead(sessionID: String) async throws {
        try await perform("POST", "/api/chat/sessions/\(sessionID)/read")
    }
}
