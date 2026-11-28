import Foundation

// MARK: - Switching a project's workflow (`POST /api/projects/{id}/workflow`)

/// Issues on a status the target workflow does not list, and where the server suggests moving them.
public struct StatusMappingRequirement: Codable, Hashable, Sendable, Identifiable {
    public var statusKey: IssueStatus
    public var issueCount: Int
    public var suggestedStatusKey: IssueStatus

    public var id: String { statusKey.rawValue }

    public init(statusKey: IssueStatus, issueCount: Int, suggestedStatusKey: IssueStatus) {
        self.statusKey = statusKey
        self.issueCount = issueCount
        self.suggestedStatusKey = suggestedStatusKey
    }

    enum CodingKeys: String, CodingKey {
        case statusKey = "status_key"
        case issueCount = "issue_count"
        case suggestedStatusKey = "suggested_status_key"
    }
}

/// Issues on a status both workflows list, so they keep it.
public struct StatusIssueCount: Codable, Hashable, Sendable, Identifiable {
    public var statusKey: IssueStatus
    public var issueCount: Int

    public var id: String { statusKey.rawValue }

    public init(statusKey: IssueStatus, issueCount: Int) {
        self.statusKey = statusKey
        self.issueCount = issueCount
    }

    enum CodingKeys: String, CodingKey {
        case statusKey = "status_key"
        case issueCount = "issue_count"
    }
}

/// What a workflow switch would do to the project's issues, from a dry run.
public struct WorkflowMappingPlan: Codable, Hashable, Sendable {
    public var required: [StatusMappingRequirement]
    public var unchanged: [StatusIssueCount]
    public var totalIssues: Int
    public var affectedIssues: Int

    public init(
        required: [StatusMappingRequirement] = [], unchanged: [StatusIssueCount] = [], totalIssues: Int = 0, affectedIssues: Int = 0
    ) {
        self.required = required
        self.unchanged = unchanged
        self.totalIssues = totalIssues
        self.affectedIssues = affectedIssues
    }

    enum CodingKeys: String, CodingKey {
        case required, unchanged
        case totalIssues = "total_issues"
        case affectedIssues = "affected_issues"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        required = try c.decodeIfPresent([StatusMappingRequirement].self, forKey: .required) ?? []
        unchanged = try c.decodeIfPresent([StatusIssueCount].self, forKey: .unchanged) ?? []
        totalIssues = try c.decodeIfPresent(Int.self, forKey: .totalIssues) ?? 0
        affectedIssues = try c.decodeIfPresent(Int.self, forKey: .affectedIssues) ?? 0
    }

    /// Issues that change status.
    public var movingCount: Int { required.reduce(0) { $0 + $1.issueCount } }
    /// Issues that keep their status.
    public var stayingCount: Int { unchanged.reduce(0) { $0 + $1.issueCount } }

    /// The web's starting choice for each status that has to move: the
    /// server's suggestion when the target lists it, else the target's first status.
    public func defaultMapping(targetKeys: [IssueStatus]) -> [IssueStatus: IssueStatus] {
        var mapping: [IssueStatus: IssueStatus] = [:]
        for requirement in required {
            if targetKeys.contains(requirement.suggestedStatusKey) {
                mapping[requirement.statusKey] = requirement.suggestedStatusKey
            } else if let first = targetKeys.first {
                mapping[requirement.statusKey] = first
            }
        }
        return mapping
    }

    /// Whether every status that has to move has a destination in the target.
    public func isComplete(_ mapping: [IssueStatus: IssueStatus], targetKeys: [IssueStatus]) -> Bool {
        required.allSatisfy { requirement in
            guard let target = mapping[requirement.statusKey] else { return false }
            return targetKeys.contains(target)
        }
    }
}

/// Body of `POST /api/projects/{id}/workflow`. A nil workflow switches back to Default.
public struct SetProjectWorkflowRequest: Encodable, Sendable, Equatable {
    public var workflowID: String?
    public var statusMapping: [IssueStatus: IssueStatus]?
    public var dryRun: Bool

    public init(workflowID: String?, statusMapping: [IssueStatus: IssueStatus]? = nil, dryRun: Bool = false) {
        self.workflowID = workflowID
        self.statusMapping = statusMapping
        self.dryRun = dryRun
    }

    enum CodingKeys: String, CodingKey {
        case workflowID = "workflow_id"
        case statusMapping = "status_mapping"
        case dryRun = "dry_run"
    }

    /// `workflow_id` always goes out, null for Default; the mapping only when there is one.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(workflowID, forKey: .workflowID)
        if let statusMapping, !statusMapping.isEmpty {
            let keyed = Dictionary(uniqueKeysWithValues: statusMapping.map { ($0.key.rawValue, $0.value.rawValue) })
            try c.encode(keyed, forKey: .statusMapping)
        }
        try c.encode(dryRun, forKey: .dryRun)
    }
}

/// The server's answer to a dry run.
public struct ProjectWorkflowDryRun: Decodable, Sendable {
    public var plan: WorkflowMappingPlan
}

/// The server's answer to a switch: the project as it now is and how many issues moved.
public struct ProjectWorkflowSwitchResult: Decodable, Sendable {
    public var project: Project?
    public var updatedIssues: Int

    enum CodingKeys: String, CodingKey {
        case project
        case updatedIssues = "updated_issues"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        project = try c.decodeIfPresent(Project.self, forKey: .project)
        updatedIssues = try c.decodeIfPresent(Int.self, forKey: .updatedIssues) ?? 0
    }
}

extension IssueWorkflow {
    /// The workflow a project uses: the one it names, else Default (as `resolveProjectWorkflow` on the web).
    public static func resolve(for project: Project, in workflows: [IssueWorkflow]) -> IssueWorkflow? {
        if let id = project.workflowID, let named = workflows.first(where: { $0.id == id }) { return named }
        return workflows.first(where: \.isDefault)
    }

    /// Steps that hand the issue to someone.
    public var handoffCount: Int { steps.filter { $0.handler.type != .none }.count }

    /// Whether `project` uses this workflow. Default covers every project that names none.
    public func isUsed(by project: Project) -> Bool {
        isDefault ? project.workflowID == nil : projectIDs.contains(project.id) || project.workflowID == id
    }

    /// Admins and a project's member lead switch its workflow (`canManageProjectWorkflow` on the server).
    public static func canSwitch(for project: Project, userID: String, role: MemberRole?) -> Bool {
        if role?.canAdminister == true { return true }
        return project.leadType == .member && project.leadID == userID
    }
}

// MARK: - Private projects a workspace owner can join (`GET /api/projects/private`)

/// A private project as a workspace owner sees it from settings: who is in
/// it, never what is in it.
public struct PrivateProjectOverview: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var icon: String?
    public var leadType: ActorType?
    public var leadID: String?
    public var createdAt: Date?
    public var archivedAt: Date?
    public var isMember: Bool
    public var members: [ProjectMember]

    public init(
        id: String, title: String, icon: String? = nil, leadType: ActorType? = nil, leadID: String? = nil, createdAt: Date? = nil,
        archivedAt: Date? = nil, isMember: Bool = false, members: [ProjectMember] = []
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.leadType = leadType
        self.leadID = leadID
        self.createdAt = createdAt
        self.archivedAt = archivedAt
        self.isMember = isMember
        self.members = members
    }

    enum CodingKeys: String, CodingKey {
        case id, title, icon, members
        case leadType = "lead_type"
        case leadID = "lead_id"
        case createdAt = "created_at"
        case archivedAt = "archived_at"
        case isMember = "is_member"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        leadType = try c.decodeIfPresent(ActorType.self, forKey: .leadType)
        leadID = try c.decodeIfPresent(String.self, forKey: .leadID)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        archivedAt = try? c.decodeIfPresent(Date.self, forKey: .archivedAt)
        isMember = try c.decodeIfPresent(Bool.self, forKey: .isMember) ?? false
        members = try c.decodeIfPresent([ProjectMember].self, forKey: .members) ?? []
    }

    /// Members with a person lead first: they are who to ask before stepping in.
    public var membersLeadFirst: [ProjectMember] {
        guard leadType == .member, let leadID else { return members }
        return members.filter { $0.userID == leadID } + members.filter { $0.userID != leadID }
    }

    public func isLead(_ member: ProjectMember) -> Bool { leadType == .member && member.userID == leadID }
}

public struct PrivateProjectOverviewList: Decodable, Sendable {
    public var projects: [PrivateProjectOverview]

    enum CodingKeys: String, CodingKey { case projects }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        projects = try c.decodeIfPresent([PrivateProjectOverview].self, forKey: .projects) ?? []
    }
}
