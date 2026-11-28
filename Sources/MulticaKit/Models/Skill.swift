import Foundation

/// A workspace skill as lists return it: no `SKILL.md` body.
public struct SkillSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var name: String
    public var description: String
    public var createdBy: String?
    public var createdAt: Date?
    public var updatedAt: Date?
    /// Only on agent-scoped lists.
    public var enabled: Bool?
    /// Where an imported skill came from (`config.origin`), when known.
    public var config: [String: JSONValue]

    public init(
        id: String, workspaceID: String = "", name: String, description: String = "", createdBy: String? = nil,
        createdAt: Date? = nil, updatedAt: Date? = nil, enabled: Bool? = nil, config: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.name = name
        self.description = description
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.enabled = enabled
        self.config = config
    }

    /// The source URL of an imported skill.
    public var sourceURL: String? {
        if case .object(let origin) = config["origin"], case .string(let url) = origin["source_url"] ?? origin["url"] { return url }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, enabled, config
        case workspaceID = "workspace_id"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled)
        config = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .config)) ?? [:]
    }
}

public struct SkillFile: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var path: String
    public var content: String

    public init(id: String = UUID().uuidString, path: String, content: String) {
        self.id = id
        self.path = path
        self.content = content
    }

    enum CodingKeys: String, CodingKey { case id, path, content }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? path
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
    }
}

/// A skill with its `SKILL.md` body and supporting files.
public struct Skill: Codable, Hashable, Sendable, Identifiable {
    public var summary: SkillSummary
    public var content: String
    public var files: [SkillFile]

    public var id: String { summary.id }

    public init(summary: SkillSummary, content: String = "", files: [SkillFile] = []) {
        self.summary = summary
        self.content = content
        self.files = files
    }

    enum CodingKeys: String, CodingKey { case content, files }

    public init(from decoder: any Decoder) throws {
        summary = try SkillSummary(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        files = try c.decodeIfPresent([SkillFile].self, forKey: .files) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        try summary.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(content, forKey: .content)
        try c.encode(files, forKey: .files)
    }
}

/// Create (all of name required) or update (omitted fields unchanged) a skill.
public struct SkillWriteRequest: Encodable, Sendable, Equatable {
    public struct File: Encodable, Sendable, Equatable {
        public var path: String
        public var content: String

        public init(path: String, content: String) {
            self.path = path
            self.content = content
        }
    }

    public var name: String?
    public var description: String?
    public var content: String?
    public var files: [File]?

    public init(name: String? = nil, description: String? = nil, content: String? = nil, files: [File]? = nil) {
        self.name = name
        self.description = description
        self.content = content
        self.files = files
    }
}
