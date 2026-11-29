import Foundation

/// A member auto-subscribed to every issue the autopilot files. The server
/// takes members only; `userType` is on the wire for later expansion.
public struct AutopilotSubscriber: Codable, Hashable, Sendable {
    public var userType: String
    public var userID: String
    public var createdAt: Date?

    public init(userType: String = "member", userID: String, createdAt: Date? = nil) {
        self.userType = userType
        self.userID = userID
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case userType = "user_type"
        case userID = "user_id"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userType = (try? c.decodeIfPresent(String.self, forKey: .userType)) ?? "member"
        userID = try c.decode(String.self, forKey: .userID)
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil
    }
}

/// A member granted edit and run access on top of the creator and
/// workspace owners and admins, who always have it.
public struct AutopilotCollaborator: Codable, Hashable, Sendable, Identifiable {
    public var userType: String
    public var userID: String
    public var grantedBy: String?
    public var createdAt: Date?

    public var id: String { userID }

    public init(userType: String = "member", userID: String, grantedBy: String? = nil, createdAt: Date? = nil) {
        self.userType = userType
        self.userID = userID
        self.grantedBy = grantedBy
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case userType = "user_type"
        case userID = "user_id"
        case grantedBy = "granted_by"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userType = (try? c.decodeIfPresent(String.self, forKey: .userType)) ?? "member"
        userID = try c.decode(String.self, forKey: .userID)
        grantedBy = (try? c.decodeIfPresent(String.self, forKey: .grantedBy)) ?? nil
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil
    }
}

/// `{"collaborators":[...]}`, the answer to a grant or revoke.
public struct AutopilotCollaboratorList: Decodable, Sendable {
    public var collaborators: [AutopilotCollaborator]

    enum CodingKeys: String, CodingKey { case collaborators }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        collaborators = (try? c.decodeIfPresent([AutopilotCollaborator].self, forKey: .collaborators)) ?? []
    }
}

/// Someone who may edit, run and manage an autopilot's triggers, and why.
public struct AutopilotAccessEntry: Hashable, Sendable, Identifiable {
    public enum Reason: Hashable, Sendable {
        /// Made the autopilot.
        case creator
        /// Workspace owner or admin.
        case workspaceAdmin(MemberRole)
        /// Granted explicitly; the only kind that can be removed.
        case collaborator
    }

    public var userID: String
    public var reason: Reason
    public var id: String { userID }

    public init(userID: String, reason: Reason) {
        self.userID = userID
        self.reason = reason
    }
}

/// The server's autopilot permission rules (`autopilotWriteByOwnership`,
/// `memberCanWriteAutopilot`): everyone in the workspace who can see the
/// autopilot can view it; the creator, workspace owners and admins, and
/// granted collaborators can edit and run it; only the creator and owners
/// and admins can change who is granted.
public enum AutopilotAccess {
    /// Those who always have access, creator first then owners and admins,
    /// in the directory's order.
    public static func implicitEntries(for autopilot: Autopilot, members: [Member]) -> [AutopilotAccessEntry] {
        var entries: [AutopilotAccessEntry] = []
        if autopilot.createdByType == .member, let creator = autopilot.createdByID, !creator.isEmpty {
            entries.append(AutopilotAccessEntry(userID: creator, reason: .creator))
        }
        for member in members where member.role.canAdminister && !entries.contains(where: { $0.userID == member.userID }) {
            entries.append(AutopilotAccessEntry(userID: member.userID, reason: .workspaceAdmin(member.role)))
        }
        return entries
    }

    /// Members who could be granted: not already granted, and not someone
    /// who has access anyway.
    public static func candidates(
        for autopilot: Autopilot, members: [Member], collaborators: [AutopilotCollaborator]
    ) -> [Member] {
        let excluded = Set(implicitEntries(for: autopilot, members: members).map(\.userID) + collaborators.map(\.userID))
        return members.filter { !excluded.contains($0.userID) }
    }

    /// Whether this member may edit and run the autopilot.
    public static func canWrite(
        _ autopilot: Autopilot, userID: String, role: MemberRole?, collaborators: [AutopilotCollaborator]
    ) -> Bool {
        canManage(autopilot, userID: userID, role: role) || collaborators.contains { $0.userID == userID }
    }

    /// Whether this member may grant and revoke access.
    public static func canManage(_ autopilot: Autopilot, userID: String, role: MemberRole?) -> Bool {
        if role?.canAdminister == true { return true }
        return autopilot.createdByType == .member && autopilot.createdByID == userID
    }
}
