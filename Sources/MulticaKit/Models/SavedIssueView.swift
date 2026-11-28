import Foundation

public struct IssueViewVisibility: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Only the owner sees it.
    public static let `private`: IssueViewVisibility = "private"
    /// Everyone in the workspace sees it.
    public static let workspace: IssueViewVisibility = "workspace"
}

/// A saved issue view: a named filter and display over the workspace's
/// issues, shared with the web app. `query` and `display` are open documents
/// the web defines; this client reads and writes the keys it understands and
/// keeps the rest untouched.
public struct SavedIssueView: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var ownerID: String
    public var name: String
    public var scopeType: String
    public var scopeID: String?
    public var scopeVariant: String?
    public var visibility: IssueViewVisibility
    public var definitionVersion: Int
    public var query: [String: JSONValue]
    public var display: [String: JSONValue]
    public var revision: Int
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: String, workspaceID: String = "", ownerID: String = "", name: String, scopeType: String = "workspace",
        scopeID: String? = nil, scopeVariant: String? = nil, visibility: IssueViewVisibility = .private,
        definitionVersion: Int = 1, query: [String: JSONValue] = [:], display: [String: JSONValue] = [:], revision: Int = 1,
        createdAt: Date? = nil, updatedAt: Date? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.ownerID = ownerID
        self.name = name
        self.scopeType = scopeType
        self.scopeID = scopeID
        self.scopeVariant = scopeVariant
        self.visibility = visibility
        self.definitionVersion = definitionVersion
        self.query = query
        self.display = display
        self.revision = revision
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var filters: IssueFilters { IssueFilters(viewQuery: query) }
    public var issueDisplay: IssueDisplay { IssueDisplay(viewDisplay: display) }
    /// Conditions saved on the web that this client can't show or apply.
    public var unsupportedConditions: [String] { IssueFilters.unsupportedConditions(in: query) }

    enum CodingKeys: String, CodingKey {
        case id, name, visibility, query, display, revision
        case workspaceID = "workspace_id"
        case ownerID = "owner_id"
        case scopeType = "scope_type"
        case scopeID = "scope_id"
        case scopeVariant = "scope_variant"
        case definitionVersion = "definition_version"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        ownerID = try c.decodeIfPresent(String.self, forKey: .ownerID) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        scopeType = try c.decodeIfPresent(String.self, forKey: .scopeType) ?? "workspace"
        scopeID = try c.decodeIfPresent(String.self, forKey: .scopeID)
        scopeVariant = try c.decodeIfPresent(String.self, forKey: .scopeVariant)
        visibility = try c.decodeIfPresent(IssueViewVisibility.self, forKey: .visibility) ?? .private
        definitionVersion = try c.decodeIfPresent(Int.self, forKey: .definitionVersion) ?? 1
        query = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .query)) ?? [:]
        display = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .display)) ?? [:]
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 1
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

/// Body of `POST /api/issue-views`.
public struct CreateIssueViewRequest: Encodable, Sendable {
    public var name: String
    public var scopeType = "workspace"
    public var scopeID: String?
    public var visibility: IssueViewVisibility
    public var definitionVersion = 1
    public var query: [String: JSONValue]
    public var display: [String: JSONValue]

    public init(name: String, visibility: IssueViewVisibility, filters: IssueFilters, display: IssueDisplay) {
        self.name = name
        self.visibility = visibility
        self.query = filters.viewQuery()
        self.display = display.viewDisplay()
    }

    enum CodingKeys: String, CodingKey {
        case name, visibility, query, display
        case scopeType = "scope_type"
        case scopeID = "scope_id"
        case definitionVersion = "definition_version"
    }
}

/// Body of `PATCH /api/issue-views/{id}`. The server rejects a stale `expectedRevision`.
public struct UpdateIssueViewRequest: Encodable, Sendable {
    public var name: String?
    public var visibility: IssueViewVisibility?
    public var query: [String: JSONValue]?
    public var display: [String: JSONValue]?
    public var expectedRevision: Int

    public init(
        expectedRevision: Int, name: String? = nil, visibility: IssueViewVisibility? = nil, query: [String: JSONValue]? = nil,
        display: [String: JSONValue]? = nil
    ) {
        self.expectedRevision = expectedRevision
        self.name = name
        self.visibility = visibility
        self.query = query
        self.display = display
    }

    enum CodingKeys: String, CodingKey {
        case name, visibility, query, display
        case expectedRevision = "expected_revision"
    }
}
