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

    /// Slack, DingTalk, WeCom and Telegram: the server checks the credentials
    /// with the platform before it stores them.
    public func connectChannel(
        workspaceID: String, channel: MessagingChannel, agentID: String, credentials: ChannelCredentials
    ) async throws -> ChannelInstallation {
        guard let path = channel.credentialsInstallPath else {
            throw APIError.transport("\(channel.displayName) doesn't connect with credentials")
        }
        return try await post(
            "/api/workspaces/\(workspaceID)/\(path)", query: [URLQueryItem(name: "agent_id", value: agentID)], body: credentials)
    }

    /// Starts Lark's device flow; the session carries the QR.
    public func beginLarkInstall(workspaceID: String, agentID: String, region: String = "feishu") async throws -> ChannelInstallSession {
        try await post(
            "/api/workspaces/\(workspaceID)/lark/install/begin",
            query: [URLQueryItem(name: "agent_id", value: agentID), URLQueryItem(name: "region", value: region)])
    }

    public func larkInstallStatus(workspaceID: String, sessionID: String) async throws -> ChannelInstallSession {
        try await get("/api/workspaces/\(workspaceID)/lark/install/\(sessionID)/status")
    }

    /// Starts (or, with the same key, resumes) a WeCom scan install. The QR
    /// comes on a later status poll.
    public func beginWecomInstall(workspaceID: String, agentID: String, idempotencyKey: String) async throws -> ChannelInstallSession {
        var request = try makeRequest(
            method: "POST", path: "/api/workspaces/\(workspaceID)/wecom/install/begin",
            query: [URLQueryItem(name: "agent_id", value: agentID)], body: nil)
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        return try await execute(request)
    }

    public func wecomInstallStatus(workspaceID: String, sessionID: String) async throws -> ChannelInstallSession {
        try await get("/api/workspaces/\(workspaceID)/wecom/install/\(sessionID)")
    }

    public func beginWeixinLogin(workspaceID: String, agentID: String) async throws -> WeixinLogin {
        try await post("/api/workspaces/\(workspaceID)/weixin/logins", query: [URLQueryItem(name: "agent_id", value: agentID)])
    }

    /// One poll; with a verification code it also submits the code.
    public func pollWeixinLogin(workspaceID: String, loginID: String, verifyCode: String = "") async throws -> WeixinLogin {
        try await post("/api/workspaces/\(workspaceID)/weixin/logins/\(loginID)/poll", body: ["verify_code": verifyCode])
    }

    public func cancelWeixinLogin(workspaceID: String, loginID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/weixin/logins/\(loginID)")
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

    /// Everything published into the workspace, newest version first. Admins only.
    public func pluginPackages(workspaceID: String) async throws -> [PluginPackage] {
        let list: PluginPackageList = try await get("/api/workspaces/\(workspaceID)/plugins/packages")
        return list.packages
    }

    /// Publishes a zip bundle (the manifest and every file it names) as a new version.
    public func publishPluginPackage(workspaceID: String, bundle: Data, filename: String) async throws -> PluginPackage {
        var form = MultipartForm()
        form.addFile(name: "bundle", filename: filename, contentType: "application/zip", data: bundle)
        var request = try makeRequest(
            method: "POST", path: "/api/workspaces/\(workspaceID)/plugins/packages", query: [], body: form.encoded())
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        return try await execute(request)
    }

    public func deletePluginPackage(workspaceID: String, packageID: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/plugins/packages/\(packageID)")
    }

    /// Step one of installing: writes nothing, answers with what consent covers.
    public func previewPlugin(workspaceID: String, versionID: String) async throws -> PluginPreview {
        try await post("/api/workspaces/\(workspaceID)/plugins/preview", body: ["version_id": versionID])
    }

    /// Step two: installs (or upgrades to) the previewed version with the scopes consented to.
    public func installPlugin(workspaceID: String, versionID: String, grantedScopes: [String]) async throws -> PluginInstallation {
        try await post(
            "/api/workspaces/\(workspaceID)/plugins", body: PluginInstallBody(version_id: versionID, granted_scopes: grantedScopes))
    }

    /// Merged over the stored values server-side; an empty secret clears it.
    public func configurePlugin(workspaceID: String, id: String, values: [String: JSONValue]) async throws -> PluginInstallation {
        try await put("/api/workspaces/\(workspaceID)/plugins/\(id)/config", body: ["values": JSONValue.object(values)])
    }

    /// What an `mcp` hook's server offers now, with what is approved.
    public func pluginMCPTools(workspaceID: String, id: String, hookKey: String) async throws -> [PluginMCPTool] {
        let list: PluginMCPToolList = try await get("/api/workspaces/\(workspaceID)/plugins/\(id)/mcp/\(hookKey)/tools")
        return list.tools
    }

    /// Pins the complete approved set; an empty list withdraws the hook.
    public func approvePluginMCPTools(workspaceID: String, id: String, hookKey: String, tools: [String]) async throws -> PluginInstallation
    {
        try await put("/api/workspaces/\(workspaceID)/plugins/\(id)/mcp/\(hookKey)/tools", body: ["tools": tools])
    }

    private struct PluginInstallBody: Encodable, Sendable {
        var version_id: String
        var granted_scopes: [String]
    }
}
