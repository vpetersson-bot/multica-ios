import Foundation

// Personal settings: API tokens and inbox notification preferences
// (packages/core/types/workspace.ts, notification-preference.ts).

public struct PersonalAccessToken: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var tokenPrefix: String
    public var expiresAt: Date?
    public var lastUsedAt: Date?
    public var createdAt: Date?
    /// The plaintext token. Only the create response carries it, once.
    public var token: String?

    public init(
        id: String, name: String, tokenPrefix: String, expiresAt: Date? = nil, lastUsedAt: Date? = nil, createdAt: Date? = nil,
        token: String? = nil
    ) {
        self.id = id
        self.name = name
        self.tokenPrefix = tokenPrefix
        self.expiresAt = expiresAt
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.token = token
    }

    enum CodingKeys: String, CodingKey {
        case id, name, token
        case tokenPrefix = "token_prefix"
        case expiresAt = "expires_at"
        case lastUsedAt = "last_used_at"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        tokenPrefix = try c.decodeIfPresent(String.self, forKey: .tokenPrefix) ?? ""
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        token = try c.decodeIfPresent(String.self, forKey: .token)
    }

    /// Lifetimes the web form offers; `nil` never expires. 90 days is the default.
    public static let expiryOptions: [Int?] = [30, 90, 365, nil]
    public static let defaultExpiryDays = 90

    public func isExpired(at now: Date = .now) -> Bool { expiresAt.map { $0 <= now } ?? false }
}

/// One inbox notification setting.
public struct NotificationPreferenceKey: Hashable, Sendable, Identifiable {
    public let key: String
    /// The value the server assumes when the key is missing.
    public let defaultValue: String
    public var id: String { key }

    public init(_ key: String, default defaultValue: String = NotificationPreferences.all) {
        self.key = key
        self.defaultValue = defaultValue
    }
}

/// The current workspace's inbox preferences: keys map to `"all"` or
/// `"muted"` (`others_issues` uses `"key_updates"` instead of `"muted"`).
/// Missing keys mean their default.
public struct NotificationPreferences: Codable, Hashable, Sendable {
    public static let all = "all"
    public static let muted = "muted"
    public static let keyUpdates = "key_updates"

    public var workspaceID: String?
    public var preferences: [String: String]
    /// The server still wants an answer to its first-run auto-archive question.
    public var autoArchivePrompt: Bool

    public init(workspaceID: String? = nil, preferences: [String: String] = [:], autoArchivePrompt: Bool = false) {
        self.workspaceID = workspaceID
        self.preferences = preferences
        self.autoArchivePrompt = autoArchivePrompt
    }

    enum CodingKeys: String, CodingKey {
        case preferences
        case workspaceID = "workspace_id"
        case autoArchivePrompt = "auto_archive_prompt"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID)
        preferences = try c.decodeIfPresent([String: String].self, forKey: .preferences) ?? [:]
        autoArchivePrompt = try c.decodeIfPresent(Bool.self, forKey: .autoArchivePrompt) ?? false
    }

    // MARK: Keys, in the web tab's sections

    public static let othersIssues = NotificationPreferenceKey("others_issues", default: keyUpdates)

    public static let assignments = NotificationPreferenceKey("assignments")
    public static let mentions = NotificationPreferenceKey("mentions")
    public static let reactions = NotificationPreferenceKey("reactions")
    public static let statusChanges = NotificationPreferenceKey("status_changes", default: muted)
    public static let comments = NotificationPreferenceKey("comments")
    /// Only shown while `comments` is on.
    public static let squadHandoffs = NotificationPreferenceKey("squad_handoffs")
    public static let updates = NotificationPreferenceKey("updates")
    public static let newProjectIssues = NotificationPreferenceKey("new_issues")
    public static let agentActivity = NotificationPreferenceKey("agent_activity")
    public static let system = NotificationPreferenceKey("system_notifications")
    /// Only shown while `system_notifications` is on.
    public static let chatReplies = NotificationPreferenceKey("chat_replies")

    public static let autoArchiveCompleted = NotificationPreferenceKey("auto_archive_completed")
    public static let autoArchiveOnAgentTrigger = NotificationPreferenceKey("auto_archive_on_agent_trigger")
    public static let autoArchiveKeys: [NotificationPreferenceKey] = [
        autoArchiveCompleted, autoArchiveOnAgentTrigger,
        NotificationPreferenceKey("auto_archive_on_comment", default: muted),
        NotificationPreferenceKey("auto_archive_on_status", default: muted),
        NotificationPreferenceKey("auto_archive_on_assignee", default: muted),
        NotificationPreferenceKey("auto_archive_on_priority", default: muted),
        NotificationPreferenceKey("auto_archive_on_project", default: muted),
        NotificationPreferenceKey("auto_archive_on_dates", default: muted),
        NotificationPreferenceKey("auto_archive_on_labels", default: muted),
    ]

    public func value(_ key: NotificationPreferenceKey) -> String { preferences[key.key] ?? key.defaultValue }

    public func isOn(_ key: NotificationPreferenceKey) -> Bool { value(key) != Self.muted }

    /// The keys to send to move from `self` to `target`: only values that differ,
    /// with defaults written out so a reset reaches the server.
    public func patch(to target: [String: String]) -> [String: String] {
        target.filter { key, value in preferences[key] != value }
    }

    // MARK: Auto-archive presets

    public enum AutoArchivePreset: String, CaseIterable, Sendable {
        case never, completed, handled, custom
    }

    public var autoArchivePreset: AutoArchivePreset {
        let on = Set(Self.autoArchiveKeys.filter(isOn).map(\.key))
        switch on {
        case []: return .never
        case [Self.autoArchiveCompleted.key]: return .completed
        case [Self.autoArchiveCompleted.key, Self.autoArchiveOnAgentTrigger.key]: return .handled
        default: return .custom
        }
    }

    /// All nine auto-archive keys written out explicitly, as the web does.
    public static func autoArchiveValues(enabled: Set<String>) -> [String: String] {
        Dictionary(uniqueKeysWithValues: autoArchiveKeys.map { ($0.key, enabled.contains($0.key) ? all : muted) })
    }

    public static func autoArchiveValues(for preset: AutoArchivePreset) -> [String: String]? {
        switch preset {
        case .never: autoArchiveValues(enabled: [])
        case .completed: autoArchiveValues(enabled: [autoArchiveCompleted.key])
        case .handled: autoArchiveValues(enabled: [autoArchiveCompleted.key, autoArchiveOnAgentTrigger.key])
        case .custom: nil
        }
    }
}
