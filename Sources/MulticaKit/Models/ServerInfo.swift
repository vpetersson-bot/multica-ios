import Foundation

/// `GET /api/config`: what this server allows and how it is deployed.
/// Answered without authentication, so the app uses it to check that an
/// address really is a Multica server before asking for a sign-in code.
public struct ServerInfo: Codable, Hashable, Sendable {
    public var allowSignup: Bool
    public var workspaceCreationDisabled: Bool
    public var googleClientID: String?
    /// `cloud`, `self_host` or `unknown`.
    public var deployment: String
    public var serverVersion: String?
    public var attachmentPublicURL: String?

    public init(
        allowSignup: Bool = true, workspaceCreationDisabled: Bool = false, googleClientID: String? = nil,
        deployment: String = "unknown", serverVersion: String? = nil, attachmentPublicURL: String? = nil
    ) {
        self.allowSignup = allowSignup
        self.workspaceCreationDisabled = workspaceCreationDisabled
        self.googleClientID = googleClientID
        self.deployment = deployment
        self.serverVersion = serverVersion
        self.attachmentPublicURL = attachmentPublicURL
    }

    public var isSelfHosted: Bool { deployment == "self_host" }

    enum CodingKeys: String, CodingKey {
        case allowSignup = "allow_signup"
        case workspaceCreationDisabled = "workspace_creation_disabled"
        case googleClientID = "google_client_id"
        case deployment = "daemon_setup_target"
        case serverVersion = "server_version"
        case attachmentPublicURL = "attachment_public_url"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowSignup = (try? c.decodeIfPresent(Bool.self, forKey: .allowSignup)) ?? true
        workspaceCreationDisabled = (try? c.decodeIfPresent(Bool.self, forKey: .workspaceCreationDisabled)) ?? false
        googleClientID = (try? c.decodeIfPresent(String.self, forKey: .googleClientID)).flatMap { $0?.isEmpty == false ? $0 : nil }
        deployment = (try? c.decodeIfPresent(String.self, forKey: .deployment)) ?? "unknown"
        serverVersion = try? c.decodeIfPresent(String.self, forKey: .serverVersion)
        attachmentPublicURL = try? c.decodeIfPresent(String.self, forKey: .attachmentPublicURL)
    }
}
