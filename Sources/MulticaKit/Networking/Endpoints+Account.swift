import Foundation

// Personal settings: profile, API tokens and inbox notification preferences,
// as the web client calls them (packages/core/api/client.ts).

extension APIClient {
    private struct CreateTokenBody: Codable, Sendable {
        var name: String
        var expires_in_days: Int?
    }

    private struct PreferencesBody: Codable, Sendable {
        var preferences: [String: String]
    }

    /// Uploads an image and makes it the signed-in person's avatar.
    public func uploadAvatar(_ data: Data, filename: String, contentType: String) async throws -> User {
        let attachment = try await uploadFile(data, filename: filename, contentType: contentType)
        return try await updateMe(UpdateMeRequest(avatarURL: attachment.url))
    }

    public func personalAccessTokens() async throws -> [PersonalAccessToken] { try await get("/api/tokens") }

    /// Answers with the token including its plaintext, which is never shown again.
    public func createPersonalAccessToken(name: String, expiresInDays: Int?) async throws -> PersonalAccessToken {
        try await post("/api/tokens", body: CreateTokenBody(name: name, expires_in_days: expiresInDays))
    }

    public func revokePersonalAccessToken(id: String) async throws { try await perform("DELETE", "/api/tokens/\(id)") }

    public func notificationPreferences() async throws -> NotificationPreferences { try await get("/api/notification-preferences") }

    /// Sends only the keys that changed.
    public func updateNotificationPreferences(_ changes: [String: String]) async throws -> NotificationPreferences {
        try await patch("/api/notification-preferences", body: PreferencesBody(preferences: changes))
    }

    /// Answers the first-run auto-archive question; applies to every workspace still asking.
    public func answerAutoArchivePrompt(_ preferences: [String: String]) async throws -> NotificationPreferences {
        try await post("/api/notification-preferences/auto-archive-prompt", body: PreferencesBody(preferences: preferences))
    }
}
