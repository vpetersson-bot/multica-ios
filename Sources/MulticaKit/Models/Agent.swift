import Foundation

/// The subset of an agent the app needs for display, assignment and chat.
public struct Agent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var name: String
    public var description: String
    public var avatarURL: String?
    public var runtimeID: String
    public var runtimeAvailability: String?
    public var archivedAt: Date?

    public init(
        id: String, workspaceID: String, name: String, description: String = "", avatarURL: String? = nil,
        runtimeID: String = "", runtimeAvailability: String? = nil, archivedAt: Date? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.name = name
        self.description = description
        self.avatarURL = avatarURL
        self.runtimeID = runtimeID
        self.runtimeAvailability = runtimeAvailability
        self.archivedAt = archivedAt
    }

    public var isArchived: Bool { archivedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case workspaceID = "workspace_id"
        case avatarURL = "avatar_url"
        case runtimeID = "runtime_id"
        case runtimeAvailability = "runtime_availability"
        case archivedAt = "archived_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        runtimeID = try c.decodeIfPresent(String.self, forKey: .runtimeID) ?? ""
        runtimeAvailability = try c.decodeIfPresent(String.self, forKey: .runtimeAvailability)
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
    }
}

public struct Squad: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var avatarURL: String?

    public init(id: String, name: String, avatarURL: String? = nil) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case avatarURL = "avatar_url"
    }
}
