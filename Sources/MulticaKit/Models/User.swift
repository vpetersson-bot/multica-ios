import Foundation

public struct User: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var email: String
    public var avatarURL: String?
    public var language: String?
    public var timezone: String?
    public var profileDescription: String?
    public var createdAt: Date?
    public var updatedAt: Date?
    /// When first-run onboarding was finished; nil until then (and on servers that predate it).
    public var onboardedAt: Date?

    public init(
        id: String, name: String, email: String, avatarURL: String? = nil, language: String? = nil,
        timezone: String? = nil, profileDescription: String? = nil, createdAt: Date? = nil, updatedAt: Date? = nil,
        onboardedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.avatarURL = avatarURL
        self.language = language
        self.timezone = timezone
        self.profileDescription = profileDescription
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.onboardedAt = onboardedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, email, language, timezone
        case avatarURL = "avatar_url"
        case profileDescription = "profile_description"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case onboardedAt = "onboarded_at"
    }
}

public struct UpdateMeRequest: Encodable, Sendable {
    public var name: String?
    public var avatarURL: String?
    public var language: String?
    /// `""` clears it.
    public var profileDescription: String?
    /// An IANA zone name; `""` goes back to following the device.
    public var timezone: String?

    public init(
        name: String? = nil, avatarURL: String? = nil, language: String? = nil, profileDescription: String? = nil,
        timezone: String? = nil
    ) {
        self.name = name
        self.avatarURL = avatarURL
        self.language = language
        self.profileDescription = profileDescription
        self.timezone = timezone
    }

    enum CodingKeys: String, CodingKey {
        case name, language, timezone
        case avatarURL = "avatar_url"
        case profileDescription = "profile_description"
    }
}
