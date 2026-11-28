import Foundation

// Workspace administration: general settings, invitations, share links and
// the billing summary (packages/core/types/workspace.ts, api/schemas.ts).

/// A partial `PATCH /api/workspaces/{id}`: only fields that changed are sent.
public struct UpdateWorkspaceRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var context: String?
    public var issuePrefix: String?
    public var avatarURL: String?
    /// Replaces the whole settings object; merge into the current one first.
    public var settings: [String: JSONValue]?
    /// Replaces the whole repository list.
    public var repos: [WorkspaceRepo]?

    public init(
        name: String? = nil, description: String? = nil, context: String? = nil, issuePrefix: String? = nil, avatarURL: String? = nil,
        settings: [String: JSONValue]? = nil, repos: [WorkspaceRepo]? = nil
    ) {
        self.name = name
        self.description = description
        self.context = context
        self.issuePrefix = issuePrefix
        self.avatarURL = avatarURL
        self.settings = settings
        self.repos = repos
    }

    public var isEmpty: Bool { self == UpdateWorkspaceRequest() }

    enum CodingKeys: String, CodingKey {
        case name, description, context, settings, repos
        case issuePrefix = "issue_prefix"
        case avatarURL = "avatar_url"
    }
}

/// A repository agents in the workspace can work in.
public struct WorkspaceRepo: Codable, Hashable, Sendable, Identifiable {
    public var url: String
    public var description: String?
    public var id: String { url }

    public init(url: String, description: String? = nil) {
        self.url = url
        self.description = description
    }

    /// Host and path, lower-cased host, without `.git`, slashes or default
    /// ports, so `git@github.com:a/b.git` and `https://github.com/a/b` match.
    public static func identity(_ url: String) -> String {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        var host = ""
        var path = ""
        if !text.contains("://"), let at = text.firstIndex(of: "@"), let colon = text[at...].firstIndex(of: ":") {
            host = String(text[text.index(after: at)..<colon])
            path = String(text[text.index(after: colon)...])
        } else {
            if !text.contains("://") { text = "https://" + text }
            guard let components = URLComponents(string: text), let parsedHost = components.host else {
                return url.lowercased()
            }
            host = parsedHost
            let scheme = components.scheme?.lowercased() ?? ""
            if let port = components.port {
                let defaults = ["ssh": 22, "git": 9418, "http": 80, "https": 443]
                if defaults[scheme] != port { host += ":\(port)" }
            }
            path = components.path
        }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(".git") { path.removeLast(4) }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return host.lowercased() + "/" + path
    }

    public var isGitHub: Bool { Self.identity(url).hasPrefix("github.com/") }
}

/// The workspace fields the General page edits, with the agent context the
/// shared `Workspace` model leaves out.
public struct WorkspaceSettings: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var slug: String
    public var description: String?
    public var context: String?
    public var issuePrefix: String
    public var avatarURL: String?
    public var settings: [String: JSONValue]
    public var repos: [WorkspaceRepo]

    public init(
        id: String, name: String, slug: String, description: String? = nil, context: String? = nil, issuePrefix: String,
        avatarURL: String? = nil, settings: [String: JSONValue] = [:], repos: [WorkspaceRepo] = []
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.description = description
        self.context = context
        self.issuePrefix = issuePrefix
        self.avatarURL = avatarURL
        self.settings = settings
        self.repos = repos
    }

    enum CodingKeys: String, CodingKey {
        case id, name, slug, description, context, settings, repos
        case issuePrefix = "issue_prefix"
        case avatarURL = "avatar_url"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        slug = try c.decode(String.self, forKey: .slug)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        context = try c.decodeIfPresent(String.self, forKey: .context)
        issuePrefix = try c.decodeIfPresent(String.self, forKey: .issuePrefix) ?? ""
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        settings = (try? c.decodeIfPresent([String: JSONValue].self, forKey: .settings)) ?? [:]
        repos = (try? c.decodeIfPresent([WorkspaceRepo].self, forKey: .repos)) ?? []
    }

    /// A settings switch is on unless it is stored as exactly `false`.
    public func flag(_ key: String) -> Bool { settings[key] != .bool(false) }

    /// The whole settings object with one key changed, as `PATCH` replaces it.
    public func settings(setting key: String, to value: JSONValue) -> [String: JSONValue] {
        var merged = settings
        merged[key] = value
        return merged
    }

    /// The issue status a merged pull request moves its issue to, or `"none"`.
    /// Older workspaces only have `pr_auto_complete_enabled`.
    public var prMergeStatus: String {
        switch settings["pr_merge_status"] {
        case .string(let value):
            let key = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return key.isEmpty ? "none" : key
        case nil, .null?:
            return settings["pr_auto_complete_enabled"] == .bool(false) ? "none" : "done"
        default:
            return "none"
        }
    }

    public var workspace: Workspace {
        Workspace(id: id, name: name, slug: slug, description: description, issuePrefix: issuePrefix, avatarURL: avatarURL)
    }

    /// Normalises typed text the way the web prefix dialog does: upper case,
    /// letters and digits only, at most 10 characters.
    public static func normalizedIssuePrefix(_ text: String) -> String {
        String(
            text.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.prefix(10).map(Character.init))
    }

    /// The changed fields between `self` and an edited copy.
    public func changes(to edited: WorkspaceSettings) -> UpdateWorkspaceRequest {
        var request = UpdateWorkspaceRequest()
        let name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != self.name { request.name = name }
        if (edited.description ?? "") != (description ?? "") { request.description = edited.description ?? "" }
        if (edited.context ?? "") != (context ?? "") { request.context = edited.context ?? "" }
        if edited.avatarURL != avatarURL, let url = edited.avatarURL { request.avatarURL = url }
        return request
    }
}

public struct InvitationStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let pending: InvitationStatus = "pending"
    public static let accepted: InvitationStatus = "accepted"
    public static let declined: InvitationStatus = "declined"
    public static let expired: InvitationStatus = "expired"
}

public struct Invitation: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String?
    public var inviteeEmail: String
    public var role: MemberRole
    public var status: InvitationStatus
    public var inviterName: String?
    public var createdAt: Date?
    public var expiresAt: Date?
    public var projectIDs: [String]?

    public init(
        id: String, workspaceID: String? = nil, inviteeEmail: String, role: MemberRole, status: InvitationStatus = .pending,
        inviterName: String? = nil, createdAt: Date? = nil, expiresAt: Date? = nil, projectIDs: [String]? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.inviteeEmail = inviteeEmail
        self.role = role
        self.status = status
        self.inviterName = inviterName
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.projectIDs = projectIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, role, status
        case workspaceID = "workspace_id"
        case inviteeEmail = "invitee_email"
        case inviterName = "inviter_name"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case projectIDs = "project_ids"
    }
}

public struct WorkspaceShareLink: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var code: String
    public var role: MemberRole
    public var expiresAt: Date?
    public var maxUses: Int?
    public var useCount: Int
    public var isActive: Bool
    public var creatorName: String?
    public var createdAt: Date?

    public init(
        id: String, code: String, role: MemberRole, expiresAt: Date? = nil, maxUses: Int? = nil, useCount: Int = 0,
        isActive: Bool = true, creatorName: String? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.code = code
        self.role = role
        self.expiresAt = expiresAt
        self.maxUses = maxUses
        self.useCount = useCount
        self.isActive = isActive
        self.creatorName = creatorName
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, code, role
        case expiresAt = "expires_at"
        case maxUses = "max_uses"
        case useCount = "use_count"
        case isActive = "is_active"
        case creatorName = "creator_name"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        role = try c.decodeIfPresent(MemberRole.self, forKey: .role) ?? .member
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        maxUses = try c.decodeIfPresent(Int.self, forKey: .maxUses)
        useCount = try c.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        creatorName = try c.decodeIfPresent(String.self, forKey: .creatorName)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }

    /// Lifetimes in hours the web offers; `nil` never expires. Seven days is the default.
    public static let expiryOptions: [Int?] = [24, 168, 720, nil]
    public static let defaultExpiryHours = 168

    /// `{web origin}/join?code={code}`.
    public func url(webOrigin: URL) -> URL {
        var components = URLComponents(url: webOrigin, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.path = components.path.trimmingSuffix("/") + "/join"
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        return components.url ?? webOrigin
    }
}

/// What the workspace's billing page summarises. Plan and status are open
/// strings and are shown as the server sends them.
public struct BillingSummary: Decodable, Hashable, Sendable {
    public struct Entitlement: Decodable, Hashable, Sendable {
        public var plan: String
        public var status: String
        public var seats: Int?
        public var currentPeriodEnd: Date?

        enum CodingKeys: String, CodingKey {
            case plan, status, seats
            case currentPeriodEnd = "current_period_end"
        }
    }

    public struct Actions: Decodable, Hashable, Sendable {
        public var portal: Bool?
    }

    public var entitlement: Entitlement
    public var billingInterval: String?
    public var humanMembers: Int?
    public var cancelAtPeriodEnd: Bool?
    public var availableActions: Actions?

    enum CodingKeys: String, CodingKey {
        case entitlement
        case billingInterval = "billing_interval"
        case humanMembers = "human_members"
        case cancelAtPeriodEnd = "cancel_at_period_end"
        case availableActions = "available_actions"
    }
}

/// Who may do what on the workspace pages (`packages/core/permissions/rules.ts`).
public struct WorkspacePermissions: Sendable, Equatable {
    public let role: MemberRole?
    public let ownerCount: Int

    public init(role: MemberRole?, ownerCount: Int) {
        self.role = role
        self.ownerCount = ownerCount
    }

    public init(members: [Member], userID: String) {
        self.init(
            role: members.first { $0.userID == userID }?.role,
            ownerCount: members.filter { $0.role == .owner }.count)
    }

    public var canUpdateSettings: Bool { role?.canAdminister ?? false }
    public var canManageMembers: Bool { role?.canAdminister ?? false }
    public var canDeleteWorkspace: Bool { role == .owner }
    /// The sole owner has to hand over ownership (or delete the workspace) first.
    public var canLeave: Bool { role != nil && !(role == .owner && ownerCount <= 1) }

    /// Admins can't touch owners; nobody edits themselves from the list.
    public func canEdit(_ member: Member, selfUserID: String) -> Bool {
        guard canManageMembers, member.userID != selfUserID else { return false }
        return member.role != .owner || role == .owner
    }

    /// The roles `member` can be given. Only owners promote to owner, and a
    /// guest becomes a member or admin before an owner. Guest is offered only
    /// to someone who already is one; making a guest needs a project picker.
    public func assignableRoles(for member: Member) -> [MemberRole] {
        var roles: [MemberRole] = []
        if role == .owner, member.role != .guest { roles.append(.owner) }
        roles += [.admin, .member]
        if member.role == .guest { roles.append(.guest) }
        return roles
    }

    /// The last owner can't be demoted.
    public func canChangeRole(of member: Member, to newRole: MemberRole) -> Bool {
        if member.role == .owner, newRole != .owner, ownerCount <= 1 { return false }
        return newRole != member.role
    }
}

extension ServerConfiguration {
    /// Where the web app lives: Multica Cloud's API is on `api.`, and
    /// self-hosted servers usually serve both from one origin.
    public var webURL: URL {
        guard var components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false), let host = components.host else {
            return apiURL
        }
        if host.hasPrefix("api."), host.split(separator: ".").count > 2 { components.host = String(host.dropFirst(4)) }
        components.path = ""
        return components.url ?? apiURL
    }

    /// A settings page on the web, for what the app hands over to the browser.
    public func webSettingsURL(workspaceSlug: String, tab: String) -> URL {
        var components = URLComponents(url: webURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.path = "/\(workspaceSlug)/settings"
        components.queryItems = [URLQueryItem(name: "tab", value: tab)]
        return components.url ?? webURL
    }
}
