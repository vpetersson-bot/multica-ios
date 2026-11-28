import Foundation

/// A doc's metadata as the tree lists it.
public struct DocSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var folderID: String?
    public var title: String
    /// Bumped by every save; writes send it back as `base_revision`.
    public var revision: Int
    public var versionCount: Int
    public var createdByType: ActorType
    public var createdByID: String
    public var updatedByType: ActorType
    public var updatedByID: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, folderID: String? = nil, title: String, revision: Int = 1, versionCount: Int = 1,
        createdByType: ActorType = .member, createdByID: String = "", updatedByType: ActorType = .member,
        updatedByID: String = "", createdAt: Date = .distantPast, updatedAt: Date = .distantPast
    ) {
        self.id = id
        self.folderID = folderID
        self.title = title
        self.revision = revision
        self.versionCount = versionCount
        self.createdByType = createdByType
        self.createdByID = createdByID
        self.updatedByType = updatedByType
        self.updatedByID = updatedByID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, revision
        case folderID = "folder_id"
        case versionCount = "version_count"
        case createdByType = "created_by_type"
        case createdByID = "created_by_id"
        case updatedByType = "updated_by_type"
        case updatedByID = "updated_by_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        folderID = try c.decodeIfPresent(String.self, forKey: .folderID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        // Never default the revision: a write built on a made-up one would be refused or, worse, accepted.
        revision = try c.decode(Int.self, forKey: .revision)
        versionCount = try c.decodeIfPresent(Int.self, forKey: .versionCount) ?? 1
        createdByType = try c.decodeIfPresent(ActorType.self, forKey: .createdByType) ?? .member
        createdByID = try c.decodeIfPresent(String.self, forKey: .createdByID) ?? ""
        updatedByType = try c.decodeIfPresent(ActorType.self, forKey: .updatedByType) ?? createdByType
        updatedByID = try c.decodeIfPresent(String.self, forKey: .updatedByID) ?? createdByID
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

/// A doc with its Markdown body.
public struct Doc: Codable, Hashable, Sendable, Identifiable {
    public var summary: DocSummary
    public var content: String

    public init(summary: DocSummary, content: String) {
        self.summary = summary
        self.content = content
    }

    public var id: String { summary.id }
    public var title: String { summary.title }
    public var revision: Int { summary.revision }

    enum CodingKeys: String, CodingKey { case content }

    public init(from decoder: any Decoder) throws {
        summary = try DocSummary(from: decoder)
        // Required: an autosave built on a missing body would erase the doc.
        content = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .content)
    }

    public func encode(to encoder: any Encoder) throws {
        try summary.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(content, forKey: .content)
    }
}

public struct DocFolder: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var parentID: String?
    public var title: String
    public var createdByType: ActorType
    public var createdByID: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, parentID: String? = nil, title: String, createdByType: ActorType = .member, createdByID: String = "",
        createdAt: Date = .distantPast, updatedAt: Date = .distantPast
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.createdByType = createdByType
        self.createdByID = createdByID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title
        case parentID = "parent_id"
        case createdByType = "created_by_type"
        case createdByID = "created_by_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        parentID = try c.decodeIfPresent(String.self, forKey: .parentID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        createdByType = try c.decodeIfPresent(ActorType.self, forKey: .createdByType) ?? .member
        createdByID = try c.decodeIfPresent(String.self, forKey: .createdByID) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

/// `GET /api/docs`: every folder and doc in the workspace, flat.
public struct DocTree: Codable, Hashable, Sendable {
    public var folders: [DocFolder]
    public var docs: [DocSummary]

    public init(folders: [DocFolder] = [], docs: [DocSummary] = []) {
        self.folders = folders
        self.docs = docs
    }

    enum CodingKeys: String, CodingKey { case folders, docs }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folders = (try? c.decodeIfPresent([DocFolder].self, forKey: .folders)) ?? []
        docs = (try? c.decodeIfPresent([DocSummary].self, forKey: .docs)) ?? []
    }
}

public struct DocVersionAction: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let create: DocVersionAction = "create"
    public static let edit: DocVersionAction = "edit"
    public static let restore: DocVersionAction = "restore"
}

/// One saved version of a doc. Lists leave out `content`; the single-version
/// route includes it.
public struct DocVersion: Codable, Hashable, Sendable, Identifiable {
    public var number: Int
    public var title: String
    public var authorType: ActorType
    public var authorID: String
    public var message: String
    public var action: DocVersionAction
    /// The version a restore brought back.
    public var actionRef: Int?
    public var contributors: [ActorRef]
    public var createdAt: Date
    public var updatedAt: Date
    public var content: String?

    public var id: Int { number }

    public init(
        number: Int, title: String, authorType: ActorType = .member, authorID: String = "", message: String = "",
        action: DocVersionAction = .edit, actionRef: Int? = nil, contributors: [ActorRef] = [],
        createdAt: Date = .distantPast, updatedAt: Date = .distantPast, content: String? = nil
    ) {
        self.number = number
        self.title = title
        self.authorType = authorType
        self.authorID = authorID
        self.message = message
        self.action = action
        self.actionRef = actionRef
        self.contributors = contributors
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.content = content
    }

    /// Everyone whose edits the version carries; the author for older versions.
    public var people: [ActorRef] {
        contributors.count > 1 ? contributors : [ActorRef(type: authorType, id: authorID)]
    }

    private struct Contributor: Codable {
        var type: ActorType
        var id: String
    }

    enum CodingKeys: String, CodingKey {
        case number, title, message, action, contributors, content
        case authorType = "author_type"
        case authorID = "author_id"
        case actionRef = "action_ref"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = try c.decode(Int.self, forKey: .number)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        authorType = try c.decodeIfPresent(ActorType.self, forKey: .authorType) ?? .member
        authorID = try c.decodeIfPresent(String.self, forKey: .authorID) ?? ""
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
        action = try c.decodeIfPresent(DocVersionAction.self, forKey: .action) ?? .edit
        actionRef = try? c.decodeIfPresent(Int.self, forKey: .actionRef)
        contributors =
            ((try? c.decodeIfPresent([Contributor].self, forKey: .contributors)) ?? nil)?
            .map { ActorRef(type: $0.type, id: $0.id) } ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        content = try c.decodeIfPresent(String.self, forKey: .content)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(number, forKey: .number)
        try c.encode(title, forKey: .title)
        try c.encode(authorType, forKey: .authorType)
        try c.encode(authorID, forKey: .authorID)
        try c.encode(message, forKey: .message)
        try c.encode(action, forKey: .action)
        try c.encodeIfPresent(actionRef, forKey: .actionRef)
        try c.encode(contributors.map { Contributor(type: $0.type, id: $0.id) }, forKey: .contributors)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(content, forKey: .content)
    }
}

/// Who may delete a doc or folder. Mirrors the server rule: owners and
/// admins delete anything; members delete what they, or an agent they
/// own, created; guests have no docs. The server stays authoritative.
public enum DocPermissions {
    public static func canDelete(
        createdByType: ActorType, createdByID: String, userID: String, role: MemberRole?,
        agentOwnerID: (String) -> String?
    ) -> Bool {
        guard let role, role != .guest else { return false }
        if role.canAdminister { return true }
        if createdByType == .member { return createdByID == userID }
        if createdByType == .agent { return agentOwnerID(createdByID) == userID }
        return false
    }
}
