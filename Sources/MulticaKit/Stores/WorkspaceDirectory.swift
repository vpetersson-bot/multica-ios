import Foundation
import Observation

/// Workspace-wide reference data: who is who, which statuses and labels
/// exist. Screens resolve actor names and status styling through here.
@MainActor
@Observable
public final class WorkspaceDirectory {
    public private(set) var members: [Member] = []
    public private(set) var agents: [Agent] = []
    /// Whether an agents request has finished at least once, so pickers can
    /// tell "still loading" from "this workspace has no agents".
    public private(set) var agentsLoaded = false
    public private(set) var squads: [Squad] = []
    public private(set) var statuses: [IssueStatusDefinition] = []
    public private(set) var labels: [IssueLabel] = []
    public private(set) var projects: [Project] = []

    private let api: APIClient
    private let workspaceID: String

    public init(api: APIClient, workspaceID: String) {
        self.api = api
        self.workspaceID = workspaceID
    }

    /// Loads everything in parallel. A failure in one list leaves the others intact.
    public func refresh() async {
        async let members = try? api.members(workspaceID: workspaceID)
        async let agents = try? api.agents()
        async let squads = try? api.squads()
        async let statuses = try? api.issueStatuses()
        async let labels = try? api.labels()
        // Archived projects too, like the web cache: issues in them still need
        // the project's name. Pickers filter them out.
        async let projects = try? api.projects(includeArchived: true)
        if let value = await members { self.members = value }
        if let value = await agents { self.agents = value }
        agentsLoaded = true
        if let value = await squads { self.squads = value }
        if let value = await statuses {
            self.statuses = value.statuses.filter { $0.archivedAt == nil }.sorted { $0.position < $1.position }
        }
        if let value = await labels { self.labels = value.labels }
        if let value = await projects { self.projects = value.projects }
    }

    /// Reloads only the agents, e.g. when a picker opens before they arrived.
    public func refreshAgents() async {
        if let value = try? await api.agents() { agents = value }
        agentsLoaded = true
    }

    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "member": if let value = try? await api.members(workspaceID: workspaceID) { members = value }
        // A daemon registering or going away changes its agents' `runtime_availability`.
        case "agent", "daemon": if let value = try? await api.agents() { agents = value }
        case "squad": if let value = try? await api.squads() { squads = value }
        case "label": if let value = try? await api.labels() { labels = value.labels }
        case "project": if let value = try? await api.projects(includeArchived: true) { projects = value.projects }
        default: break
        }
    }

    // MARK: Lookups

    /// Members are referenced by their user ID in assignee/actor fields.
    public func member(userID: String) -> Member? { members.first { $0.userID == userID } }
    public func agent(id: String) -> Agent? { agents.first { $0.id == id } }
    public func project(id: String) -> Project? { projects.first { $0.id == id } }

    public func name(of type: ActorType?, id: String?) -> String {
        guard let type, let id, !id.isEmpty else { return localized("System") }
        switch type {
        case .member: return member(userID: id)?.name ?? localized("Unknown")
        case .agent: return agent(id: id)?.name ?? localized("Unknown agent")
        case .squad: return squads.first { $0.id == id }?.name ?? localized("Squad")
        default: return localized("System")
        }
    }

    public func avatarURL(of type: ActorType?, id: String?) -> URL? {
        guard let type, let id else { return nil }
        let string: String? =
            switch type {
            case .member: member(userID: id)?.avatarURL
            case .agent: agent(id: id)?.avatarURL
            case .squad: squads.first { $0.id == id }?.avatarURL
            default: nil
            }
        return api.server.resolve(string)
    }

    /// The workspace definition for a status key, falling back to a built-in look.
    public func statusDefinition(for status: IssueStatus) -> IssueStatusDefinition {
        if let match = statuses.first(where: { $0.key == status }) { return match }
        return IssueStatusDefinition.builtIn(status)
    }

    /// Statuses in board order; built-ins when the workspace list hasn't loaded.
    public var orderedStatuses: [IssueStatusDefinition] {
        statuses.isEmpty ? IssueStatus.builtInOrder.map(IssueStatusDefinition.builtIn) : statuses
    }

    /// People and agents an issue can be assigned to, agents first like the web picker.
    public var assignableActors: [ActorRef] {
        agents.filter { !$0.isArchived }.map { ActorRef(type: .agent, id: $0.id) }
            + squads.map { ActorRef(type: .squad, id: $0.id) }
            + members.filter { $0.role != .guest }.map { ActorRef(type: .member, id: $0.userID) }
    }
}

extension IssueStatusDefinition {
    /// Defaults matching the web app's built-in statuses, used before the
    /// workspace's own definitions load.
    public static func builtIn(_ status: IssueStatus) -> IssueStatusDefinition {
        let (name, category, color, icon): (String, IssueStatusCategory, String, String) =
            switch status {
            case .backlog: (localized("Backlog"), .unstarted, "#94a3b8", "dotted")
            case .todo: (localized("Todo"), .unstarted, "#64748b", "circle")
            case .inProgress: (localized("In Progress"), .started, "#f59e0b", "half")
            case .inReview: (localized("In Review"), .started, "#8b5cf6", "three_quarters")
            case .blocked: (localized("Blocked"), .started, "#ef4444", "slash")
            case .done: (localized("Done"), .done, "#22c55e", "check")
            case .cancelled: (localized("Cancelled"), .closed, "#6b7280", "cross")
            default: (status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized, .started, "#64748b", "circle")
            }
        let position = Double(IssueStatus.builtInOrder.firstIndex(of: status) ?? IssueStatus.builtInOrder.count)
        return IssueStatusDefinition(
            id: "builtin-\(status.rawValue)", key: status, name: name, category: category,
            color: color, icon: icon, isSystem: true, position: position)
    }
}
