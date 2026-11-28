import Foundation

// Publishing, installing and configuring plugins (packages/core/types/plugin.ts).
// The "catalog" is what has been published into the workspace: an admin
// installs one specific version after reading the scopes it asks for.

/// One input of a plugin's settings form, declared by its manifest and
/// rendered by the host.
public struct PluginConfigField: Decodable, Hashable, Sendable, Identifiable {
    public struct FieldType: OpenEnum {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let string: FieldType = "string"
        public static let number: FieldType = "number"
        public static let bool: FieldType = "bool"
        public static let `enum`: FieldType = "enum"
        public static let secret: FieldType = "secret"
    }

    public var key: String
    public var type: FieldType
    public var label: String
    public var description: String?
    public var required: Bool
    public var options: [String]
    public var placeholder: String?
    public var multiline: Bool

    public var id: String { key }

    public init(
        key: String, type: FieldType, label: String, description: String? = nil, required: Bool = false, options: [String] = [],
        placeholder: String? = nil, multiline: Bool = false
    ) {
        self.key = key
        self.type = type
        self.label = label
        self.description = description
        self.required = required
        self.options = options
        self.placeholder = placeholder
        self.multiline = multiline
    }

    enum CodingKeys: String, CodingKey { case key, type, label, description, required, options, placeholder, multiline }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        type = try c.decodeIfPresent(FieldType.self, forKey: .type) ?? .string
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? key
        description = try c.decodeIfPresent(String.self, forKey: .description)
        required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
        options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
        placeholder = try c.decodeIfPresent(String.self, forKey: .placeholder)
        multiline = try c.decodeIfPresent(Bool.self, forKey: .multiline) ?? false
    }
}

/// A surface or resource a plugin contributes; only named here.
public struct PluginContribution: Decodable, Hashable, Sendable {
    public var key: String
    public var type: String
    public var name: String?
}

public struct PluginHookSchedule: Decodable, Hashable, Sendable {
    public var cron: String
    public var timezone: String
    public var nextRunAt: Date?

    enum CodingKeys: String, CodingKey {
        case cron, timezone
        case nextRunAt = "next_run_at"
    }

    public init(cron: String, timezone: String, nextRunAt: Date? = nil) {
        self.cron = cron
        self.timezone = timezone
        self.nextRunAt = nextRunAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cron = try c.decodeIfPresent(String.self, forKey: .cron) ?? ""
        timezone = try c.decodeIfPresent(String.self, forKey: .timezone) ?? ""
        nextRunAt = try? c.decodeIfPresent(Date.self, forKey: .nextRunAt)
    }
}

public struct PluginHook: Decodable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var triggers: [String]
    public var transport: String
    public var schedule: PluginHookSchedule?

    public var id: String { key }

    public init(key: String, name: String, triggers: [String], transport: String = "http", schedule: PluginHookSchedule? = nil) {
        self.key = key
        self.name = name
        self.triggers = triggers
        self.transport = transport
        self.schedule = schedule
    }

    enum CodingKeys: String, CodingKey { case key, name, triggers, transport, schedule }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? key
        triggers = try c.decodeIfPresent([String].self, forKey: .triggers) ?? []
        // The preview's manifest names the transport as an object; the
        // installation flattens it to its type.
        if let type = try? c.decodeIfPresent(String.self, forKey: .transport) {
            transport = type
        } else if let object = try? c.decodeIfPresent([String: JSONValue].self, forKey: .transport) {
            transport = object["type"]?.stringValue ?? ""
        } else {
            transport = ""
        }
        schedule = try? c.decodeIfPresent(PluginHookSchedule.self, forKey: .schedule)
    }
}

public struct PluginPackageVersion: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var version: String
    public var digest: String
    public var sizeBytes: Int
    public var publishedAt: Date?
    /// The version this workspace runs now.
    public var installed: Bool

    public init(id: String, version: String, digest: String = "", sizeBytes: Int = 0, publishedAt: Date? = nil, installed: Bool = false) {
        self.id = id
        self.version = version
        self.digest = digest
        self.sizeBytes = sizeBytes
        self.publishedAt = publishedAt
        self.installed = installed
    }

    enum CodingKeys: String, CodingKey {
        case id, version, digest, installed
        case sizeBytes = "size_bytes"
        case publishedAt = "published_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        digest = try c.decodeIfPresent(String.self, forKey: .digest) ?? ""
        sizeBytes = try c.decodeIfPresent(Int.self, forKey: .sizeBytes) ?? 0
        publishedAt = try? c.decodeIfPresent(Date.self, forKey: .publishedAt)
        installed = try c.decodeIfPresent(Bool.self, forKey: .installed) ?? false
    }
}

/// One published plugin with its versions, newest first.
public struct PluginPackage: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var pluginKey: String
    public var name: String
    public var versions: [PluginPackageVersion]

    public init(id: String, pluginKey: String, name: String, versions: [PluginPackageVersion]) {
        self.id = id
        self.pluginKey = pluginKey
        self.name = name
        self.versions = versions
    }

    enum CodingKeys: String, CodingKey {
        case id, name, versions
        case pluginKey = "plugin_key"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pluginKey = try c.decodeIfPresent(String.self, forKey: .pluginKey) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? pluginKey
        versions = try c.decodeIfPresent([PluginPackageVersion].self, forKey: .versions) ?? []
    }

    public var installedVersion: PluginPackageVersion? { versions.first(where: \.installed) }
}

struct PluginPackageList: Decodable, Sendable {
    var packages: [PluginPackage]

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        packages = try c.decodeIfPresent([PluginPackage].self, forKey: .packages) ?? []
    }

    enum CodingKeys: String, CodingKey { case packages }
}

/// What the consent screen shows before anything is installed.
public struct PluginPreview: Decodable, Hashable, Sendable, Identifiable {
    public struct Manifest: Decodable, Hashable, Sendable {
        public var key: String
        public var name: String
        public var description: String?
        public var authorName: String
        public var hooks: [PluginHook]

        enum CodingKeys: String, CodingKey { case key, name, description, author, contributes }
        enum AuthorKeys: String, CodingKey { case name }
        enum ContributesKeys: String, CodingKey { case hooks }

        public init(key: String, name: String, description: String? = nil, authorName: String = "", hooks: [PluginHook] = []) {
            self.key = key
            self.name = name
            self.description = description
            self.authorName = authorName
            self.hooks = hooks
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? key
            description = try c.decodeIfPresent(String.self, forKey: .description)
            authorName =
                (try? c.nestedContainer(keyedBy: AuthorKeys.self, forKey: .author).decodeIfPresent(String.self, forKey: .name)) ?? ""
            hooks =
                (try? c.nestedContainer(keyedBy: ContributesKeys.self, forKey: .contributes).decodeIfPresent(
                    [PluginHook].self, forKey: .hooks)) ?? []
        }
    }

    public var manifest: Manifest
    public var scopes: [String]
    public var configSchema: [PluginConfigField]
    public var versionID: String
    public var version: String
    public var digest: String
    /// Installing replaces an existing installation.
    public var installed: Bool
    public var installedVersion: String?
    /// Scopes the upgrade adds over the installed version.
    public var addedScopes: [String]

    public init(
        manifest: Manifest, scopes: [String], versionID: String, version: String, installed: Bool = false, installedVersion: String? = nil,
        addedScopes: [String] = []
    ) {
        self.manifest = manifest
        self.scopes = scopes
        self.configSchema = []
        self.versionID = versionID
        self.version = version
        self.digest = ""
        self.installed = installed
        self.installedVersion = installedVersion
        self.addedScopes = addedScopes
    }

    enum CodingKeys: String, CodingKey {
        case manifest, scopes, version, digest, installed
        case configSchema = "config_schema"
        case versionID = "version_id"
        case installedVersion = "installed_version"
        case addedScopes = "added_scopes"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        manifest = try c.decode(Manifest.self, forKey: .manifest)
        scopes = try c.decodeIfPresent([String].self, forKey: .scopes) ?? []
        configSchema = (try? c.decodeIfPresent([PluginConfigField].self, forKey: .configSchema)) ?? []
        versionID = try c.decode(String.self, forKey: .versionID)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        digest = try c.decodeIfPresent(String.self, forKey: .digest) ?? ""
        installed = try c.decodeIfPresent(Bool.self, forKey: .installed) ?? false
        installedVersion = try c.decodeIfPresent(String.self, forKey: .installedVersion)
        addedScopes = try c.decodeIfPresent([String].self, forKey: .addedScopes) ?? []
    }

    public var scheduledHooks: [PluginHook] { manifest.hooks.filter { $0.schedule != nil } }
    public var id: String { versionID }
}

/// The plain-language line next to each raw scope string. The scope list is
/// the whole trust model, so the raw strings are always shown alongside.
public enum PluginScope {
    public static func description(_ scope: String) -> String {
        if scope.hasPrefix("net:") {
            let domain = String(scope.dropFirst("net:".count))
            return localized("Send data to \(domain)")
        }
        switch scope {
        case "issues:read": return localized("Read issues")
        case "issues:write": return localized("Create and edit issues")
        case "comments:read": return localized("Read comments")
        case "comments:write": return localized("Post comments")
        case "tasks:read": return localized("Read agent runs")
        case "tasks:write": return localized("Start and update agent runs")
        case "agents:read": return localized("Read the agent list")
        case "members:read": return localized("Read the member list")
        case "storage:user": return localized("Store data for each member individually")
        case "storage:workspace": return localized("Store data shared by the workspace")
        default: return localized("Unrecognized access — do not install")
        }
    }

    /// A scope this client can't describe: the consent screen warns about it.
    public static func isKnown(_ scope: String) -> Bool {
        scope.hasPrefix("net:")
            || [
                "issues:read", "issues:write", "comments:read", "comments:write", "tasks:read", "tasks:write", "agents:read",
                "members:read",
                "storage:user", "storage:workspace",
            ].contains(scope)
    }
}

extension PluginHookSchedule {
    /// "Every day at 02:00" for the cron shapes the web names; else "Custom".
    public var frequency: String {
        let fields = cron.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 5 else { return localized("Custom recurring schedule") }
        let rest = fields.dropFirst()
        if fields[0].hasPrefix("*/"), let minutes = Int(fields[0].dropFirst(2)), rest.allSatisfy({ $0 == "*" }) {
            return minutes == 1 ? localized("Every minute") : localized("Every \(minutes) minutes")
        }
        if let minute = Int(fields[0]), rest.allSatisfy({ $0 == "*" }) {
            return localized("Every hour at minute \(minute)")
        }
        if let minute = Int(fields[0]), let hour = Int(fields[1]), fields.dropFirst(2).allSatisfy({ $0 == "*" }) {
            let time = String(format: "%02d:%02d", hour, minute)
            return localized("Every day at \(time)")
        }
        return localized("Custom recurring schedule")
    }
}

/// One tool an `mcp` hook's server offers.
public struct PluginMCPTool: Decodable, Hashable, Sendable, Identifiable {
    public var name: String
    public var description: String
    public var approved: Bool
    /// Approved, but its schema has changed since.
    public var drifted: Bool

    public var id: String { name }

    public init(name: String, description: String = "", approved: Bool = false, drifted: Bool = false) {
        self.name = name
        self.description = description
        self.approved = approved
        self.drifted = drifted
    }

    enum CodingKeys: String, CodingKey { case name, description, approved, drifted }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        approved = try c.decodeIfPresent(Bool.self, forKey: .approved) ?? false
        drifted = try c.decodeIfPresent(Bool.self, forKey: .drifted) ?? false
    }

    /// What starts checked: approved tools whose schema hasn't drifted, so one
    /// tap can't re-approve a shape nobody looked at.
    public static func initialSelection(_ tools: [PluginMCPTool]) -> Set<String> {
        Set(tools.filter { $0.approved && !$0.drifted }.map(\.name))
    }
}

struct PluginMCPToolList: Decodable, Sendable {
    var tools: [PluginMCPTool]

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tools = try c.decodeIfPresent([PluginMCPTool].self, forKey: .tools) ?? []
    }

    enum CodingKeys: String, CodingKey { case tools }
}

/// A plugin's settings form being edited.
public struct PluginConfigDraft: Sendable, Equatable {
    public let fields: [PluginConfigField]
    public var values: [String: JSONValue]
    /// Typed secrets. Blank means "keep what's stored".
    public var secrets: [String: String] = [:]
    public let configuredSecrets: Set<String>

    public init(installation: PluginInstallation) {
        fields = installation.configSchema
        values = installation.config
        configuredSecrets = Set(installation.configuredSecrets)
    }

    public func string(_ key: String) -> String { values[key]?.stringValue ?? "" }

    public func bool(_ key: String) -> Bool {
        if case .bool(let value) = values[key] { return value }
        return false
    }

    public mutating func setString(_ key: String, _ value: String) { values[key] = .string(value) }
    public mutating func setBool(_ key: String, _ value: Bool) { values[key] = .bool(value) }

    /// Text in a number field: blank or not a number leaves the value unset.
    public mutating func setNumber(_ key: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let number = Double(trimmed) { values[key] = .number(number) } else { values.removeValue(forKey: key) }
    }

    public func numberText(_ key: String) -> String {
        if case .number = values[key] { return values[key]?.stringValue ?? "" }
        return ""
    }

    /// What to send: every non-secret value that has one, plus only the secrets
    /// typed now, since sending a blank would clear a stored secret.
    public var payload: [String: JSONValue] {
        let known = Set(fields.map(\.key))
        let secretKeys = Set(fields.filter { $0.type == .secret }.map(\.key))
        var result = values.filter { known.contains($0.key) && !secretKeys.contains($0.key) && $0.value != .null }
        for (key, value) in secrets where !value.isEmpty && secretKeys.contains(key) {
            result[key] = .string(value)
        }
        return result
    }
}
