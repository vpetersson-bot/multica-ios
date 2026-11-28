import Foundation

// Workspace administration: general settings, leaving and deleting,
// members, invitations, share links and the billing summary.

extension APIClient {
    private struct RoleBody: Codable, Sendable {
        var role: MemberRole
        var project_ids: [String]?
    }

    private struct InviteBody: Codable, Sendable {
        var email: String
        var role: MemberRole
        var project_ids: [String]?
    }

    private struct ShareLinkBody: Codable, Sendable {
        var role: MemberRole
        var expires_in: Int?
    }

    private struct PortalResponse: Decodable, Sendable {
        var url: String
    }

    /// The workspace with its settings, repositories and agent context.
    public func workspaceSettings(id: String) async throws -> WorkspaceSettings {
        let all: [WorkspaceSettings] = try await get("/api/workspaces")
        guard let match = all.first(where: { $0.id == id }) else { throw APIError.http(status: 404, message: "Workspace not found") }
        return match
    }

    public func updateWorkspace(id: String, _ body: UpdateWorkspaceRequest) async throws -> WorkspaceSettings {
        try await patch("/api/workspaces/\(id)", body: body)
    }

    public func uploadWorkspaceLogo(workspaceID: String, _ data: Data, filename: String, contentType: String) async throws
        -> WorkspaceSettings
    {
        let attachment = try await uploadFile(data, filename: filename, contentType: contentType)
        return try await updateWorkspace(id: workspaceID, UpdateWorkspaceRequest(avatarURL: attachment.url))
    }

    /// Deletes the workspace and everything in it. Owners only.
    public func deleteWorkspace(id: String) async throws { try await perform("DELETE", "/api/workspaces/\(id)") }

    /// Refused for the sole owner.
    public func leaveWorkspace(id: String) async throws { try await perform("POST", "/api/workspaces/\(id)/leave") }

    /// Members including guests: the server leaves guests out unless the client says it handles them.
    public func membersIncludingGuests(workspaceID: String) async throws -> [Member] {
        var request = try makeRequest(method: "GET", path: "/api/workspaces/\(workspaceID)/members", query: [], body: nil)
        request.setValue("workspace-guests-v1", forHTTPHeaderField: "X-Client-Capabilities")
        return try await execute(request)
    }

    /// `projectIDs` is required when the new role is guest.
    public func updateMemberRole(workspaceID: String, memberID: String, role: MemberRole, projectIDs: [String]? = nil) async throws
        -> Member
    {
        try await patch("/api/workspaces/\(workspaceID)/members/\(memberID)", body: RoleBody(role: role, project_ids: projectIDs))
    }

    public func removeMember(workspaceID: String, memberID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/members/\(memberID)")
    }

    public func invitations(workspaceID: String) async throws -> [Invitation] {
        var request = try makeRequest(method: "GET", path: "/api/workspaces/\(workspaceID)/invitations", query: [], body: nil)
        request.setValue("workspace-guests-v1", forHTTPHeaderField: "X-Client-Capabilities")
        return try await execute(request)
    }

    /// Sends an email invitation. Guests need at least one project.
    public func invite(workspaceID: String, email: String, role: MemberRole, projectIDs: [String]? = nil) async throws -> Invitation {
        try await post(
            "/api/workspaces/\(workspaceID)/members",
            body: InviteBody(email: email.trimmingCharacters(in: .whitespacesAndNewlines), role: role, project_ids: projectIDs))
    }

    public func revokeInvitation(workspaceID: String, invitationID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/invitations/\(invitationID)")
    }

    public func shareLinks(workspaceID: String) async throws -> [WorkspaceShareLink] {
        try await get("/api/workspaces/\(workspaceID)/share-links")
    }

    /// `expiresInHours == nil` never expires.
    public func createShareLink(workspaceID: String, role: MemberRole, expiresInHours: Int?) async throws -> WorkspaceShareLink {
        try await post("/api/workspaces/\(workspaceID)/share-links", body: ShareLinkBody(role: role, expires_in: expiresInHours))
    }

    public func revokeShareLink(workspaceID: String, linkID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/share-links/\(linkID)")
    }

    public func billingSummary() async throws -> BillingSummary { try await get("/api/cloud-subscriptions/summary") }

    /// A one-time Stripe portal address for managing the subscription.
    public func billingPortalURL() async throws -> URL {
        var request = try makeRequest(method: "POST", path: "/api/cloud-subscriptions/portal-sessions", query: [], body: nil)
        request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "Idempotency-Key")
        let response: PortalResponse = try await execute(request)
        guard let url = URL(string: response.url) else { throw APIError.decoding("portal url") }
        return url
    }
}
