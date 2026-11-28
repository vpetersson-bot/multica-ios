import Foundation

// GitHub, self-hosted forges, messaging channels, MCP servers and plugins.
// Paths are under `/api/workspaces/{id}` like the web client's.

/// The server features the Connections pages depend on (`GET /api/config`).
public struct ServerFeatures: Decodable, Sendable, Equatable {
    public var vcsIntegrationAvailable: Bool
    public var featureFlags: [String: Bool]

    public init(vcsIntegrationAvailable: Bool = false, featureFlags: [String: Bool] = [:]) {
        self.vcsIntegrationAvailable = vcsIntegrationAvailable
        self.featureFlags = featureFlags
    }

    enum CodingKeys: String, CodingKey {
        case vcsIntegrationAvailable = "vcs_integration_available"
        case featureFlags = "feature_flags"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vcsIntegrationAvailable = (try? c.decodeIfPresent(Bool.self, forKey: .vcsIntegrationAvailable)) ?? false
        featureFlags = (try? c.decodeIfPresent([String: Bool].self, forKey: .featureFlags)) ?? [:]
    }

    public var pluginsEnabled: Bool { featureFlags["plugins_v1"] ?? false }
    public var billingEnabled: Bool { featureFlags["billing_workspace_subscriptions"] ?? false }
}

extension APIClient {
    private struct MCPCreateBody: Encodable, Sendable {
        var name: String
        var config: [String: JSONValue]
    }

    private struct MCPUpdateBody: Encodable, Sendable {
        var name: String?
        var config: [String: JSONValue]?
    }

    public func serverFeatures() async throws -> ServerFeatures { try await get("/api/config") }

    // MARK: GitHub & forges

    public func gitHubInstallations(workspaceID: String) async throws -> GitHubInstallationList {
        try await get("/api/workspaces/\(workspaceID)/github/installations")
    }

    /// The GitHub App install page to open in a browser.
    public func gitHubConnectURL(workspaceID: String) async throws -> URL? {
        let response: GitHubConnectResponse = try await get("/api/workspaces/\(workspaceID)/github/connect")
        return response.url.flatMap(URL.init(string:))
    }

    public func disconnectGitHub(workspaceID: String, installationID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/github/installations/\(installationID)")
    }

    public func vcsConnections(workspaceID: String) async throws -> VCSConnectionList {
        try await get("/api/workspaces/\(workspaceID)/vcs/connections")
    }

    /// Answers with the webhook secret, shown once.
    public func connectVCS(workspaceID: String, _ body: ConnectVCSRequest) async throws -> VCSConnection {
        try await post("/api/workspaces/\(workspaceID)/vcs/connections", body: body)
    }

    public func rotateVCSWebhook(workspaceID: String, connectionID: String) async throws -> VCSConnection {
        try await post("/api/workspaces/\(workspaceID)/vcs/connections/\(connectionID)/rotate-webhook")
    }

    public func disconnectVCS(workspaceID: String, connectionID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/vcs/connections/\(connectionID)")
    }

    // MARK: Channels

    public func channelInstallations(workspaceID: String, channel: MessagingChannel) async throws -> ChannelInstallationList {
        try await get("/api/workspaces/\(workspaceID)/\(channel.rawValue)/installations")
    }

    public func disconnectChannel(workspaceID: String, channel: MessagingChannel, installationID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/\(channel.rawValue)/installations/\(installationID)")
    }

    // MARK: MCP servers

    public func mcpServers(workspaceID: String) async throws -> [WorkspaceMCPServer] {
        try await get("/api/workspaces/\(workspaceID)/mcp-servers")
    }

    public func createMCPServer(workspaceID: String, name: String, config: MCPServerConfig) async throws -> WorkspaceMCPServer {
        try await post("/api/workspaces/\(workspaceID)/mcp-servers", body: MCPCreateBody(name: name, config: config.json))
    }

    /// Renames, or replaces the stored config as a whole.
    public func updateMCPServer(workspaceID: String, id: String, name: String? = nil, config: MCPServerConfig? = nil) async throws
        -> WorkspaceMCPServer
    {
        try await put("/api/workspaces/\(workspaceID)/mcp-servers/\(id)", body: MCPUpdateBody(name: name, config: config?.json))
    }

    /// Also removes it from every agent.
    public func deleteMCPServer(workspaceID: String, id: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/mcp-servers/\(id)")
    }

    // MARK: Plugins

    public func plugins(workspaceID: String) async throws -> [PluginInstallation] {
        do {
            let list: PluginInstallationList = try await get("/api/workspaces/\(workspaceID)/plugins")
            return list.plugins
        } catch APIError.http(status: 404, _) {
            return []
        }
    }

    public func setPluginEnabled(workspaceID: String, id: String, enabled: Bool) async throws -> PluginInstallation {
        try await post("/api/workspaces/\(workspaceID)/plugins/\(id)/\(enabled ? "enable" : "disable")")
    }

    public func uninstallPlugin(workspaceID: String, id: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/plugins/\(id)")
    }
}
