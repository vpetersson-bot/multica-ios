import Foundation

// The Connections settings: GitHub and self-hosted VCS, messaging channels,
// MCP servers and plugins (packages/core/types/github.ts, vcs.ts, slack.ts…,
// plugin.ts and the MCP types in api/schemas.ts).

public struct GitHubInstallation: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var accountLogin: String
    public var accountType: String?
    public var accountAvatarURL: String?
    public var connectedBy: String?
    public var createdAt: Date?

    public init(
        id: String, accountLogin: String, accountType: String? = nil, accountAvatarURL: String? = nil, connectedBy: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.accountLogin = accountLogin
        self.accountType = accountType
        self.accountAvatarURL = accountAvatarURL
        self.connectedBy = connectedBy
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case accountLogin = "account_login"
        case accountType = "account_type"
        case accountAvatarURL = "account_avatar_url"
        case connectedBy = "connected_by"
        case createdAt = "created_at"
    }
}

public struct GitHubInstallationList: Decodable, Sendable, Equatable {
    public var installations: [GitHubInstallation]
    /// The server has a GitHub App configured; Connect is off without it.
    public var configured: Bool
    public var canManage: Bool

    public init(installations: [GitHubInstallation] = [], configured: Bool = false, canManage: Bool = false) {
        self.installations = installations
        self.configured = configured
        self.canManage = canManage
    }

    enum CodingKeys: String, CodingKey {
        case installations, configured
        case canManage = "can_manage"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        installations = try c.decodeIfPresent([GitHubInstallation].self, forKey: .installations) ?? []
        configured = try c.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        canManage = try c.decodeIfPresent(Bool.self, forKey: .canManage) ?? false
    }
}

public struct GitHubConnectResponse: Decodable, Sendable {
    public var url: String?
    public var configured: Bool?
}

public struct VCSProvider: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let forgejo: VCSProvider = "forgejo"
    public static let gitea: VCSProvider = "gitea"
    public static let gitlab: VCSProvider = "gitlab"
    public static let allCases: [VCSProvider] = [.forgejo, .gitea, .gitlab]

    public var displayName: String {
        switch self {
        case .forgejo: "Forgejo"
        case .gitea: "Gitea"
        case .gitlab: "GitLab"
        default: rawValue.capitalized
        }
    }
}

public struct VCSConnection: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var provider: VCSProvider
    public var instanceURL: String
    public var accountLogin: String
    public var webhookURL: String?
    public var webhookPath: String?
    /// Only present right after connecting or rotating, once.
    public var webhookSecret: String?

    public init(
        id: String, provider: VCSProvider, instanceURL: String, accountLogin: String, webhookURL: String? = nil,
        webhookPath: String? = nil, webhookSecret: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.instanceURL = instanceURL
        self.accountLogin = accountLogin
        self.webhookURL = webhookURL
        self.webhookPath = webhookPath
        self.webhookSecret = webhookSecret
    }

    enum CodingKeys: String, CodingKey {
        case id, provider
        case instanceURL = "instance_url"
        case accountLogin = "account_login"
        case webhookURL = "webhook_url"
        case webhookPath = "webhook_path"
        case webhookSecret = "webhook_secret"
    }

    /// What to paste into the forge's webhook settings.
    public var webhookAddress: String { (webhookURL?.isEmpty == false ? webhookURL : webhookPath) ?? "" }
}

public struct VCSConnectionList: Decodable, Sendable, Equatable {
    public var connections: [VCSConnection]
    public var configured: Bool
    public var canManage: Bool

    public init(connections: [VCSConnection] = [], configured: Bool = false, canManage: Bool = false) {
        self.connections = connections
        self.configured = configured
        self.canManage = canManage
    }

    enum CodingKeys: String, CodingKey {
        case connections, configured
        case canManage = "can_manage"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connections = try c.decodeIfPresent([VCSConnection].self, forKey: .connections) ?? []
        configured = try c.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        canManage = try c.decodeIfPresent(Bool.self, forKey: .canManage) ?? false
    }
}

public struct ConnectVCSRequest: Encodable, Sendable, Equatable {
    public var provider: VCSProvider
    public var instanceURL: String
    public var accessToken: String

    public init(provider: VCSProvider, instanceURL: String, accessToken: String) {
        self.provider = provider
        self.instanceURL = instanceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accessToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum CodingKeys: String, CodingKey {
        case provider
        case instanceURL = "instance_url"
        case accessToken = "access_token"
    }
}

// MARK: - Messaging channels

public struct MessagingChannel: OpenEnum, CaseIterable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let lark: MessagingChannel = "lark"
    public static let slack: MessagingChannel = "slack"
    public static let dingtalk: MessagingChannel = "dingtalk"
    public static let wecom: MessagingChannel = "wecom"
    public static let telegram: MessagingChannel = "telegram"
    public static let weixin: MessagingChannel = "weixin"

    /// In the web tab's order.
    public static let allCases: [MessagingChannel] = [.lark, .slack, .dingtalk, .wecom, .telegram, .weixin]

    public var displayName: String {
        switch self {
        case .lark: "Lark / Feishu"
        case .slack: "Slack"
        case .dingtalk: "DingTalk"
        case .wecom: "WeCom"
        case .telegram: "Telegram"
        case .weixin: "WeChat"
        default: rawValue.capitalized
        }
    }

    /// Admins manage every channel; agent owners also manage these for their agents.
    public var agentOwnerCanManage: Bool { self == .lark || self == .dingtalk || self == .weixin }
}

/// The fields every channel's installation shares, plus what links to its chat.
public struct ChannelInstallation: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var agentID: String
    public var status: String
    public var installedAt: Date?
    public var botUsername: String?
    public var botName: String?
    public var teamID: String?
    public var botUserID: String?
    public var appID: String?
    public var region: String?

    public init(id: String, agentID: String, status: String = "active", botUsername: String? = nil) {
        self.id = id
        self.agentID = agentID
        self.status = status
        self.botUsername = botUsername
    }

    enum CodingKeys: String, CodingKey {
        case id, status, region
        case agentID = "agent_id"
        case installedAt = "installed_at"
        case botUsername = "bot_username"
        case botName = "bot_name"
        case teamID = "team_id"
        case botUserID = "bot_user_id"
        case appID = "app_id"
    }

    public var isActive: Bool { status == "active" }

    /// Where "Open chat" goes, for the channels that have one.
    public func chatURL(on channel: MessagingChannel) -> URL? {
        switch channel {
        case .telegram: botUsername.flatMap { URL(string: "https://t.me/\($0)") }
        case .slack:
            if let teamID, let botUserID { URL(string: "https://app.slack.com/client/\(teamID)/\(botUserID)") } else { nil }
        case .lark:
            appID.flatMap {
                URL(string: "https://\(region == "lark" ? "applink.larksuite.com" : "applink.feishu.cn")/client/bot/open?appId=\($0)")
            }
        default: nil
        }
    }
}

public struct ChannelInstallationList: Decodable, Sendable, Equatable {
    public var installations: [ChannelInstallation]
    public var configured: Bool
    /// The server can connect new agents (off on older servers that don't say).
    public var installSupported: Bool
    /// WeCom only: connecting by QR scan is available too.
    public var scanInstallSupported: Bool

    public init(
        installations: [ChannelInstallation] = [], configured: Bool = false, installSupported: Bool = false,
        scanInstallSupported: Bool = false
    ) {
        self.installations = installations
        self.configured = configured
        self.installSupported = installSupported
        self.scanInstallSupported = scanInstallSupported
    }

    enum CodingKeys: String, CodingKey {
        case installations, configured
        case installSupported = "install_supported"
        case scanInstallSupported = "scan_install_supported"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        installations = try c.decodeIfPresent([ChannelInstallation].self, forKey: .installations) ?? []
        configured = try c.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        installSupported = (try? c.decodeIfPresent(Bool.self, forKey: .installSupported)) ?? false
        scanInstallSupported = (try? c.decodeIfPresent(Bool.self, forKey: .scanInstallSupported)) ?? false
    }

    /// New agents can be connected here, as the web's `available` check.
    public var isAvailable: Bool { configured && installSupported }

    public var active: [ChannelInstallation] { installations.filter(\.isActive) }
}

// MARK: - MCP servers

public struct WorkspaceMCPServer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var transport: String
    public var enabled: Bool
    public var agentCount: Int?

    public init(id: String, name: String, transport: String, enabled: Bool = true, agentCount: Int? = nil) {
        self.id = id
        self.name = name
        self.transport = transport
        self.enabled = enabled
        self.agentCount = agentCount
    }

    enum CodingKeys: String, CodingKey {
        case id, name, transport, enabled
        case agentCount = "agent_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        transport = try c.decodeIfPresent(String.self, forKey: .transport) ?? "stdio"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        agentCount = try c.decodeIfPresent(Int.self, forKey: .agentCount)
    }

    /// Letters, digits, `_` and `-`, unique in the workspace.
    public static func isValidName(_ name: String, others: [WorkspaceMCPServer]) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-" }
            && !others.contains { $0.name == name }
    }
}

/// What an MCP server runs. The server never sends it back, so an edit
/// replaces the stored config as a whole.
public enum MCPServerConfig: Sendable, Equatable {
    case stdio(command: String, args: [String], env: [String: String])
    case http(url: String, headers: [String: String])

    public var json: [String: JSONValue] {
        switch self {
        case .stdio(let command, let args, let env):
            var value: [String: JSONValue] = ["command": .string(command)]
            if !args.isEmpty { value["args"] = .array(args.map(JSONValue.string)) }
            if !env.isEmpty { value["env"] = .object(env.mapValues(JSONValue.string)) }
            return value
        case .http(let url, let headers):
            var value: [String: JSONValue] = ["type": .string("http"), "url": .string(url)]
            if !headers.isEmpty { value["headers"] = .object(headers.mapValues(JSONValue.string)) }
            return value
        }
    }

    public var isComplete: Bool {
        switch self {
        case .stdio(let command, _, _): !command.trimmingCharacters(in: .whitespaces).isEmpty
        case .http(let url, _): URL(string: url.trimmingCharacters(in: .whitespaces))?.scheme?.hasPrefix("http") == true
        }
    }

    /// `KEY=value` lines (env) or `Name: value` lines (headers) into a dictionary.
    public static func pairs(_ text: String, separator: Character) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let index = line.firstIndex(of: separator) else { continue }
            let key = line[..<index].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: index)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    /// Splits arguments on whitespace, keeping quoted runs together.
    public static func arguments(_ text: String) -> [String] {
        var args: [String] = []
        var current = ""
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character.isWhitespace {
                if !current.isEmpty { args.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { args.append(current) }
        return args
    }
}

// MARK: - Plugins

public struct PluginInstallation: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var pluginKey: String
    public var name: String
    public var description: String?
    public var version: String
    /// The published version this installation runs.
    public var packageVersionID: String?
    public var enabled: Bool
    public var grantedScopes: [String]
    /// The host-rendered settings form, in declaration order.
    public var configSchema: [PluginConfigField]
    /// The stored non-secret values. Secrets never come back.
    public var config: [String: JSONValue]
    /// The secret fields that hold a value.
    public var configuredSecrets: [String]
    public var surfaces: [PluginContribution]
    public var hooks: [PluginHook]
    public var resources: [PluginContribution]

    public init(
        id: String, pluginKey: String, name: String, description: String? = nil, version: String, enabled: Bool = true,
        grantedScopes: [String] = [], configSchema: [PluginConfigField] = [], config: [String: JSONValue] = [:],
        configuredSecrets: [String] = [], hooks: [PluginHook] = []
    ) {
        self.id = id
        self.pluginKey = pluginKey
        self.name = name
        self.description = description
        self.version = version
        self.enabled = enabled
        self.grantedScopes = grantedScopes
        self.configSchema = configSchema
        self.config = config
        self.configuredSecrets = configuredSecrets
        self.surfaces = []
        self.hooks = hooks
        self.resources = []
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, version, enabled, config, surfaces, hooks, resources
        case pluginKey = "plugin_key"
        case packageVersionID = "package_version_id"
        case grantedScopes = "granted_scopes"
        case configSchema = "config_schema"
        case configuredSecrets = "configured_secrets"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pluginKey = try c.decodeIfPresent(String.self, forKey: .pluginKey) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? pluginKey
        description = try c.decodeIfPresent(String.self, forKey: .description)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        packageVersionID = try c.decodeIfPresent(String.self, forKey: .packageVersionID)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        grantedScopes = try c.decodeIfPresent([String].self, forKey: .grantedScopes) ?? []
        configSchema = (try? c.decodeIfPresent([PluginConfigField].self, forKey: .configSchema)) ?? []
        config = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .config)) ?? [:]
        configuredSecrets = (try? c.decodeIfPresent([String].self, forKey: .configuredSecrets)) ?? []
        surfaces = (try? c.decodeIfPresent([PluginContribution].self, forKey: .surfaces)) ?? []
        hooks = (try? c.decodeIfPresent([PluginHook].self, forKey: .hooks)) ?? []
        resources = (try? c.decodeIfPresent([PluginContribution].self, forKey: .resources)) ?? []
    }

    /// Hooks whose tools an admin approves before agents can call them.
    public var mcpHooks: [PluginHook] { hooks.filter { $0.transport == "mcp" && $0.triggers.contains("agent") } }
    public var scheduledHooks: [PluginHook] { hooks.filter { $0.schedule != nil } }

    /// Surfaces, hooks and resources as one line each, as the web lists them.
    public var contributionSummaries: [String] {
        surfaces.map { "\($0.name ?? $0.key) (\($0.type))" }
            + hooks.map { "\($0.name) (\($0.triggers.joined(separator: ", ")))" }
            + resources.map { "\($0.key) (\($0.type))" }
    }
}

public struct PluginInstallationList: Decodable, Sendable {
    public var plugins: [PluginInstallation]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plugins = try c.decodeIfPresent([PluginInstallation].self, forKey: .plugins) ?? []
    }

    enum CodingKeys: String, CodingKey { case plugins }
}
