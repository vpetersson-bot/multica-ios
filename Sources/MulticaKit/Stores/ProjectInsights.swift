import Foundation

// The overview's numbers, computed the way the web project panel computes
// them (packages/views/projects/components/project-progress-section.tsx).

extension Project {
    /// The progress summary. Servers that predate `progress` only send
    /// issue_count / done_count, where done_count also counts cancelled
    /// issues; that older ratio is the best available there.
    public var progressSummary: ProjectProgress {
        if let progress { return progress }
        let completed = min(doneCount, issueCount)
        return ProjectProgress(
            scope: issueCount, completed: completed, started: 0, unstarted: issueCount - completed, cancelled: 0,
            percent: issueCount > 0 ? completed * 100 / issueCount : 0)
    }

    /// Open issues the archive confirmation mentions.
    public var openIssueCount: Int { max(0, issueCount - doneCount) }
}

/// Calendar days ("YYYY-MM-DD") as the server samples them: in UTC.
public enum ProjectDay {
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Midnight UTC of the day, or nil if it isn't a `YYYY-MM-DD` string.
    public static func date(_ day: String) -> Date? {
        let parts = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Whole days from one calendar day to another; negative when `to` is earlier.
    public static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let start = date(from), let end = date(to) else { return nil }
        return Int((end.timeIntervalSince(start) / 86_400).rounded())
    }

    /// Formats a calendar day without shifting it into the local time zone.
    public static func format(_ day: String, locale: Locale = .current) -> String {
        guard let date = date(day) else { return day }
        var style = Date.FormatStyle().month(.abbreviated).day()
        style.timeZone = calendar.timeZone
        style.locale = locale
        return date.formatted(style)
    }
}

/// What the weekly trend chart draws: the history, and the window it spans,
/// which reaches out to the due date and the forecast when they are later.
public struct ProjectTrend: Sendable, Equatable {
    public var points: [ProjectProgressPoint]
    public var start: String
    public var today: String
    /// The due date, when it falls inside the history's span or after it.
    public var due: String?
    public var forecast: ProjectProgressForecast?
    /// The last day on the x axis.
    public var end: String
    /// The largest scope, at least 1, for the y axis.
    public var maxScope: Int

    /// Nil with fewer than two samples, where the web shows no chart either.
    public init?(history: [ProjectProgressPoint], forecast: ProjectProgressForecast?, dueDate: String?) {
        guard history.count >= 2, let first = history.first, let last = history.last else { return nil }
        points = history
        start = first.date
        today = last.date
        if let dueDate, let days = ProjectDay.daysBetween(first.date, dueDate), days >= 0 {
            due = dueDate
        } else {
            due = nil
        }
        self.forecast = forecast
        end = [last.date, due, forecast?.completionDate].compactMap { $0 }.reduce(last.date) { latest, day in
            (ProjectDay.daysBetween(latest, day) ?? 0) > 0 ? day : latest
        }
        maxScope = max(history.map(\.scope).max() ?? 0, 1)
    }

    /// Days from the start to the end, at least 1.
    public var span: Int { max(ProjectDay.daysBetween(start, end) ?? 1, 1) }
}

/// The sentence under the chart about when the project will be done.
public enum ProjectForecastNote: Equatable, Sendable {
    /// Too few recent completions to forecast a finish date.
    case tooFewCompletions
    case noDueDate(date: String)
    case aheadOfDueDate(date: String, days: Int)
    case behindDueDate(date: String, days: Int)
    case onDueDate(date: String)

    /// Nil when everything in scope is done, or before there is any history.
    public init?(progress: ProjectProgress, history: [ProjectProgressPoint], forecast: ProjectProgressForecast?, dueDate: String?) {
        if progress.completed >= progress.scope { return nil }
        guard let forecast else {
            if history.count < 2 { return nil }
            self = .tooFewCompletions
            return
        }
        let date = forecast.completionDate
        guard let dueDate, let slack = ProjectDay.daysBetween(date, dueDate) else {
            self = .noDueDate(date: date)
            return
        }
        if slack > 0 {
            self = .aheadOfDueDate(date: date, days: slack)
        } else if slack < 0 {
            self = .behindDueDate(date: date, days: -slack)
        } else {
            self = .onDueDate(date: date)
        }
    }

    /// The forecast lands after the due date; the web marks it with a red dot.
    public var slipsPastDueDate: Bool {
        if case .behindDueDate = self { return true }
        return false
    }
}

/// One row of the assignee or label breakdown: done out of scope.
public struct ProjectBreakdownRow: Hashable, Sendable, Identifiable {
    public enum Subject: Hashable, Sendable {
        case assignee(ActorRef)
        case unassigned
        case label(String)
        case unlabeled
    }

    public var subject: Subject
    public var scope: Int
    public var completed: Int
    public var started: Int

    public var id: Subject { subject }

    /// The share done, in 0...1; 0 for an empty row.
    public var fraction: Double { scope > 0 ? Double(completed) / Double(scope) : 0 }

    /// Rows keep the server's order, which already ranks them.
    public static func byAssignee(_ detail: ProjectProgressDetail) -> [ProjectBreakdownRow] {
        detail.byAssignee.map { row in
            ProjectBreakdownRow(
                subject: row.actor.map(Subject.assignee) ?? .unassigned, scope: row.scope, completed: row.completed,
                started: row.started)
        }
    }

    public static func byLabel(_ detail: ProjectProgressDetail) -> [ProjectBreakdownRow] {
        detail.byLabel.map { row in
            ProjectBreakdownRow(
                subject: row.labelID.map(Subject.label) ?? .unlabeled, scope: row.scope, completed: row.completed,
                started: row.started)
        }
    }

    /// The issue filter tapping the row opens; there is no "has no label" filter to land on.
    public var issueQuery: IssueQuery? {
        var query = IssueQuery()
        switch subject {
        case .assignee(let actor): query.assigneeIDs = [actor.id]
        case .label(let id): query.labelIDs = [id]
        case .unassigned, .unlabeled: return nil
        }
        return query
    }
}

/// Who may do what on a project. Mirrors the server rules the web client
/// mirrors (project_member.go, deletion-permissions.ts); the server still decides.
public struct ProjectPermissions: Sendable, Equatable {
    public var canEdit: Bool
    public var canDelete: Bool
    public var canManageAccess: Bool
    public var canChangeLead: Bool

    /// - Parameters:
    ///   - role: the signed-in member's role; nil while members load.
    ///   - managerID: the private project's access manager, when loaded.
    public init(project: Project, userID: String, role: MemberRole?, managerID: String? = nil) {
        let guest = role == .guest
        canEdit = !guest
        let admin = role == .owner || role == .admin
        if guest || role == nil {
            canDelete = false
        } else if admin {
            canDelete = true
        } else {
            canDelete = project.creatorType == .member && project.creatorID == userID
        }
        if guest {
            canManageAccess = false
        } else if admin {
            canManageAccess = true
        } else if project.visibility != .private {
            canManageAccess = false
        } else {
            let manager = managerID ?? (project.leadType == .member ? project.leadID : nil)
            canManageAccess = manager == userID
        }
        canChangeLead = !guest && (project.visibility != .private || canManageAccess)
    }
}

/// Whether archiving should ask first: the web archives at once when nothing
/// is open and no active autopilot files into the project.
public struct ProjectArchivePlan: Sendable, Equatable {
    public var openIssues: Int
    public var activeAutopilots: Int

    public init(project: Project, autopilots: [Autopilot]) {
        openIssues = project.openIssueCount
        activeAutopilots = autopilots.filter { $0.status == .active && $0.projectID == project.id }.count
    }

    public var needsConfirmation: Bool { openIssues > 0 || activeAutopilots > 0 }
}
