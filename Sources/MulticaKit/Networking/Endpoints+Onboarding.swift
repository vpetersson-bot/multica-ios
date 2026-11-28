import Foundation

// Onboarding, my invitations and invite links (server/internal/handler/
// onboarding.go, invitation.go, share_link.go).

extension APIClient {
    private struct QuestionnaireBody: Codable, Sendable {
        var questionnaire: OnboardingQuestionnaire
    }

    private struct CompleteBody: Codable, Sendable {
        var completion_path: String?
        var workspace_id: String?
    }

    private struct CodeBody: Codable, Sendable { var code: String }

    @discardableResult
    public func saveOnboardingQuestionnaire(_ questionnaire: OnboardingQuestionnaire) async throws -> User {
        try await patch("/api/me/onboarding", body: QuestionnaireBody(questionnaire: questionnaire))
    }

    /// Marks onboarding finished; answers with the updated user.
    @discardableResult
    public func completeOnboarding(path: OnboardingCompletionPath?, workspaceID: String?) async throws -> User {
        try await post("/api/me/onboarding/complete", body: CompleteBody(completion_path: path?.rawValue, workspace_id: workspaceID))
    }

    /// Invitations addressed to me, across workspaces.
    public func myInvitations() async throws -> [MyInvitation] { try await get("/api/invitations") }

    public func myInvitation(id: String) async throws -> MyInvitation { try await get("/api/invitations/\(id)") }

    public func acceptInvitation(id: String) async throws { try await perform("POST", "/api/invitations/\(id)/accept") }

    public func declineInvitation(id: String) async throws { try await perform("POST", "/api/invitations/\(id)/decline") }

    /// Which workspace an invite link joins. Readable without joining.
    public func shareLinkPreview(code: String) async throws -> ShareLinkPreview {
        try await get("/api/share-links/\(code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code)")
    }

    /// Joins through an invite link. 404: expired or revoked; 409: already a member.
    public func joinShareLink(code: String) async throws -> JoinShareLinkResponse {
        try await post("/api/share-links/join", body: CodeBody(code: code))
    }

    /// Open issues assigned to someone, unpaged (`open_only` returns them all).
    public func openIssues(assignedTo userID: String) async throws -> IssueList {
        var query = IssueQuery()
        query.assigneeIDs = [userID]
        query.openOnly = true
        return try await issues(query)
    }
}
