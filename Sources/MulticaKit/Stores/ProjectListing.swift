import Foundation

/// The projects page's scope menu. Archived projects sit outside the
/// lifecycle scopes, in their own, as on the web.
public enum ProjectScope: String, CaseIterable, Sendable, Hashable {
    case all, active, closed, archived

    public func contains(_ project: Project) -> Bool {
        if project.archivedAt != nil { return self == .archived }
        switch self {
        case .all: return true
        case .archived: return false
        case .active: return !project.status.isClosed
        case .closed: return project.status.isClosed
        }
    }

    /// How many projects each scope holds; `all` leaves archived ones out.
    public static func counts(_ projects: [Project]) -> [ProjectScope: Int] {
        var counts: [ProjectScope: Int] = [.all: 0, .active: 0, .closed: 0, .archived: 0]
        for project in projects {
            for scope in allCases where scope.contains(project) { counts[scope, default: 0] += 1 }
        }
        return counts
    }
}

extension ProjectStatus {
    /// Completed and cancelled projects are closed.
    public var isClosed: Bool { self == .completed || self == .cancelled }

    /// Board order, for sorting.
    public var rank: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }
}

/// The sort fields of the projects page, each with its default direction.
public enum ProjectSortField: String, CaseIterable, Sendable, Hashable {
    case lastActivity = "last_activity"
    case name, priority, status, progress
    case startDate = "start_date"
    case dueDate = "due_date"
    case created

    public var defaultAscending: Bool {
        switch self {
        case .name, .status, .startDate, .dueDate: true
        case .priority, .progress, .lastActivity, .created: false
        }
    }
}

public struct ProjectSort: Sendable, Hashable {
    public var field: ProjectSortField
    public var ascending: Bool

    /// The web page's default: most recent activity first.
    public static let `default` = ProjectSort(field: .lastActivity)

    public init(field: ProjectSortField, ascending: Bool? = nil) {
        self.field = field
        self.ascending = ascending ?? field.defaultAscending
    }

    public func sorted(_ projects: [Project]) -> [Project] {
        let direction = ascending ? 1 : -1
        return projects.sorted { lhs, rhs in
            let order = compare(lhs, rhs, direction: direction)
            if order != 0 { return order < 0 }
            return lhs.title.localizedCompare(rhs.title) == .orderedAscending
        }
    }

    /// Negative when `lhs` goes first. Ties fall back to the title.
    private func compare(_ lhs: Project, _ rhs: Project, direction: Int) -> Int {
        func sign<T: Comparable>(_ a: T, _ b: T) -> Int { a == b ? 0 : (a < b ? -1 : 1) }
        switch field {
        case .name:
            let result = lhs.title.localizedCompare(rhs.title)
            return result == .orderedSame ? 0 : (result == .orderedAscending ? -direction : direction)
        // Urgent ranks highest, so descending puts it first.
        case .priority: return sign(-lhs.priority.rank, -rhs.priority.rank) * direction
        case .status: return sign(lhs.status.rank, rhs.status.rank) * direction
        case .progress: return sign(Self.progress(lhs), Self.progress(rhs)) * direction
        case .startDate: return Self.compareDays(lhs.startDate, rhs.startDate, direction: direction)
        case .dueDate: return Self.compareDays(lhs.dueDate, rhs.dueDate, direction: direction)
        case .lastActivity:
            return sign(lhs.lastActivityAt ?? lhs.updatedAt, rhs.lastActivityAt ?? rhs.updatedAt) * direction
        case .created: return sign(lhs.createdAt, rhs.createdAt) * direction
        }
    }

    /// A project without issues sorts below every project with some.
    static func progress(_ project: Project) -> Double {
        let progress = project.progressSummary
        return progress.scope > 0 ? Double(progress.completed) / Double(progress.scope) : -1
    }

    /// Calendar days compare as strings; projects without the date go last either way.
    static func compareDays(_ lhs: String?, _ rhs: String?, direction: Int) -> Int {
        if lhs == rhs { return 0 }
        guard let lhs else { return 1 }
        guard let rhs else { return -1 }
        return (lhs < rhs ? -1 : 1) * direction
    }
}
