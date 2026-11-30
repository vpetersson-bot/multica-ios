import Foundation

/// A registered runtime: one agent CLI on one machine (local) or in the cloud.
public struct AgentRuntime: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var daemonID: String?
    public var name: String
    public var customName: String?
    public var runtimeMode: String
    public var provider: String
    public var status: String
    public var deviceInfo: String
    public var ownerID: String?
    /// `private` (owner and `sharedWith` may bind agents) or `public`.
    public var visibility: String
    /// Members who may bind agents while the runtime is private.
    public var sharedWith: [String]
    /// The custom runtime profile this runtime is an instance of; nil for built-in runtimes.
    public var profileID: String?
    public var maxConcurrentTasks: Int?
    public var lastSeenAt: Date?
    public var createdAt: Date?
    public var metadata: [String: JSONValue]

    public init(
        id: String, daemonID: String? = nil, name: String, customName: String? = nil, runtimeMode: String = "local",
        provider: String = "", status: String = "online", deviceInfo: String = "", ownerID: String? = nil,
        visibility: String = "private", sharedWith: [String] = [], profileID: String? = nil, maxConcurrentTasks: Int? = nil,
        lastSeenAt: Date? = nil,
        createdAt: Date? = nil,
        metadata: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.daemonID = daemonID
        self.name = name
        self.customName = customName
        self.runtimeMode = runtimeMode
        self.provider = provider
        self.status = status
        self.deviceInfo = deviceInfo
        self.ownerID = ownerID
        self.visibility = visibility
        self.sharedWith = sharedWith
        self.profileID = profileID
        self.maxConcurrentTasks = maxConcurrentTasks
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
        self.metadata = metadata
    }

    public var isOnline: Bool { status == "online" }
    public var isCloud: Bool { runtimeMode == "cloud" }
    /// An instance of a custom runtime profile.
    public var isCustom: Bool { profileID != nil }

    /// The user-set name, else the registered one.
    public var displayName: String {
        let custom = customName?.trimmingCharacters(in: .whitespaces) ?? ""
        return custom.isEmpty ? name : custom
    }

    /// The daemon's CLI version, when it reports one.
    public var cliVersion: String? {
        for key in ["cli_version", "version"] {
            if case .string(let value) = metadata[key], !value.isEmpty { return value }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, provider, status, visibility, metadata
        case daemonID = "daemon_id"
        case customName = "custom_name"
        case runtimeMode = "runtime_mode"
        case deviceInfo = "device_info"
        case ownerID = "owner_id"
        case sharedWith = "shared_with"
        case profileID = "profile_id"
        case maxConcurrentTasks = "max_concurrent_tasks"
        case lastSeenAt = "last_seen_at"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        daemonID = try c.decodeIfPresent(String.self, forKey: .daemonID)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        customName = try c.decodeIfPresent(String.self, forKey: .customName)
        runtimeMode = try c.decodeIfPresent(String.self, forKey: .runtimeMode) ?? "local"
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "offline"
        deviceInfo = try c.decodeIfPresent(String.self, forKey: .deviceInfo) ?? ""
        ownerID = try c.decodeIfPresent(String.self, forKey: .ownerID)
        // Older servers omit it; the strictest reading is the safe default.
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility) ?? "private"
        sharedWith = try c.decodeIfPresent([String].self, forKey: .sharedWith) ?? []
        profileID = try c.decodeIfPresent(String.self, forKey: .profileID)
        maxConcurrentTasks = try c.decodeIfPresent(Int.self, forKey: .maxConcurrentTasks)
        lastSeenAt = try c.decodeIfPresent(Date.self, forKey: .lastSeenAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        metadata = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .metadata)) ?? [:]
    }
}

// MARK: - Local skills

/// A skill found on a runtime's machine, which can be imported into the workspace.
public struct RuntimeLocalSkill: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var description: String
    public var sourcePath: String
    public var provider: String
    public var root: String?
    public var plugin: String?
    public var fileCount: Int

    public var id: String { key }

    public init(
        key: String, name: String, description: String = "", sourcePath: String = "", provider: String = "", root: String? = nil,
        plugin: String? = nil, fileCount: Int = 1
    ) {
        self.key = key
        self.name = name
        self.description = description
        self.sourcePath = sourcePath
        self.provider = provider
        self.root = root
        self.plugin = plugin
        self.fileCount = fileCount
    }

    enum CodingKeys: String, CodingKey {
        case key, name, description, provider, root, plugin
        case sourcePath = "source_path"
        case fileCount = "file_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? key
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        sourcePath = try c.decodeIfPresent(String.self, forKey: .sourcePath) ?? ""
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        root = try c.decodeIfPresent(String.self, forKey: .root)
        plugin = try c.decodeIfPresent(String.self, forKey: .plugin)
        fileCount = try c.decodeIfPresent(Int.self, forKey: .fileCount) ?? 0
    }
}

/// A request the daemon answers asynchronously: poll until it is no longer pending or running.
public struct RuntimeRequestStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let pending: RuntimeRequestStatus = "pending"
    public static let running: RuntimeRequestStatus = "running"
    public static let completed: RuntimeRequestStatus = "completed"
    public static let conflict: RuntimeRequestStatus = "conflict"
    public static let failed: RuntimeRequestStatus = "failed"
    public static let timeout: RuntimeRequestStatus = "timeout"

    public var isInFlight: Bool { self == .pending || self == .running }
}

public struct RuntimeLocalSkillList: Codable, Hashable, Sendable {
    public var id: String
    public var status: RuntimeRequestStatus
    public var skills: [RuntimeLocalSkill]
    public var supported: Bool
    public var error: String?

    public init(id: String, status: RuntimeRequestStatus, skills: [RuntimeLocalSkill] = [], supported: Bool = true, error: String? = nil) {
        self.id = id
        self.status = status
        self.skills = skills
        self.supported = supported
        self.error = error
    }

    enum CodingKeys: String, CodingKey { case id, status, skills, supported, error }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = try c.decode(RuntimeRequestStatus.self, forKey: .status)
        skills = try c.decodeIfPresent([RuntimeLocalSkill].self, forKey: .skills) ?? []
        supported = try c.decodeIfPresent(Bool.self, forKey: .supported) ?? true
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

public struct RuntimeLocalSkillImport: Codable, Hashable, Sendable {
    public struct Conflict: Codable, Hashable, Sendable {
        public var existingSkillID: String
        public var canOverwrite: Bool

        enum CodingKeys: String, CodingKey {
            case existingSkillID = "existing_skill_id"
            case canOverwrite = "can_overwrite"
        }
    }

    public var id: String
    public var status: RuntimeRequestStatus
    public var skill: Skill?
    public var conflict: Conflict?
    public var error: String?
}

public struct RuntimeLocalSkillImportRequest: Encodable, Sendable, Equatable {
    public var skillKey: String
    public var name: String?
    public var description: String?
    /// `overwrite` replaces `targetSkillID` after a conflict.
    public var action: String?
    public var targetSkillID: String?
    public var supportsConflict: Bool

    public init(
        skillKey: String, name: String? = nil, description: String? = nil, action: String? = nil, targetSkillID: String? = nil,
        supportsConflict: Bool = true
    ) {
        self.skillKey = skillKey
        self.name = name
        self.description = description
        self.action = action
        self.targetSkillID = targetSkillID
        self.supportsConflict = supportsConflict
    }

    enum CodingKeys: String, CodingKey {
        case name, description, action
        case skillKey = "skill_key"
        case targetSkillID = "target_skill_id"
        case supportsConflict = "supports_conflict"
    }
}
