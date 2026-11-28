import Foundation

public struct MemberRole: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let owner: MemberRole = "owner"
    public static let admin: MemberRole = "admin"
    public static let member: MemberRole = "member"
    public static let guest: MemberRole = "guest"

    public var canAdminister: Bool { self == .owner || self == .admin }
}

public struct Workspace: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var slug: String
    public var description: String?
    public var issuePrefix: String
    public var avatarURL: String?
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: String, name: String, slug: String, description: String? = nil, issuePrefix: String,
        avatarURL: String? = nil, createdAt: Date? = nil, updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.description = description
        self.issuePrefix = issuePrefix
        self.avatarURL = avatarURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, slug, description
        case issuePrefix = "issue_prefix"
        case avatarURL = "avatar_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        slug = try c.decode(String.self, forKey: .slug)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        issuePrefix = try c.decodeIfPresent(String.self, forKey: .issuePrefix) ?? ""
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

/// A workspace member joined with their user profile (`GET /api/workspaces/{id}/members`).
public struct Member: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var userID: String
    public var role: MemberRole
    public var name: String
    public var email: String
    public var avatarURL: String?
    public var createdAt: Date?

    public init(
        id: String, workspaceID: String, userID: String, role: MemberRole, name: String, email: String, avatarURL: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.workspaceID = workspaceID
        self.userID = userID
        self.role = role
        self.name = name
        self.email = email
        self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case id, role, name, email
        case workspaceID = "workspace_id"
        case userID = "user_id"
        case avatarURL = "avatar_url"
        case createdAt = "created_at"
    }
}
