import Foundation

/// The server-evaluated issue query behind the web app's list and board
/// (`POST /api/issues/table/*`). Membership, counts and order are computed on
/// the server against the whole workspace, so the app shows exactly what the
/// web shows for the same filters, however large the workspace.
public struct IssueTableQuery: Encodable, Hashable, Sendable {
    public enum Scope: Hashable, Sendable {
        case workspace
        case project(id: String)
    }

    public var scope: Scope = .workspace
    public var filters = IssueFilters()
    public var search: String?
    public var sortField: IssueSortField = .updatedAt
    public var ascending = false
    public var includeSubIssues = true
    /// The viewer's calendar day (`YYYY-MM-DD`) that due-date buckets resolve against.
    public var today: String?
    /// Issues agents are running on, from `/api/working-agents`; sent when
    /// `filters.agentRunning` is set. An empty list matches nothing.
    public var workingIssueIDs: [String]?

    public init(
        scope: Scope = .workspace, filters: IssueFilters = IssueFilters(), search: String? = nil,
        display: IssueDisplay = IssueDisplay(), today: String? = nil, workingIssueIDs: [String]? = nil
    ) {
        self.scope = scope
        self.filters = filters
        self.search = search
        self.sortField = display.sortField
        self.ascending = display.ascending
        self.includeSubIssues = display.showSubIssues
        self.today = today
        self.workingIssueIDs = workingIssueIDs
    }

    enum CodingKeys: String, CodingKey { case scope, filters, search, sort }

    private struct ScopeBody: Encodable {
        var kind: String
        var project_id: String?
    }

    private struct SortBody: Encodable {
        var field: String
        var direction: String
    }

    private struct FiltersBody: Encodable {
        var statuses: [String]?
        var priorities: [String]?
        var assignees: [ActorFilter]?
        var include_no_assignee: Bool?
        var creators: [ActorFilter]?
        var project_ids: [String]?
        var include_no_project: Bool?
        var label_ids: [String]?
        var relations: [String]?
        var due_dates: [String]?
        var today: String?
        var negate: [String]?
        var working_issue_ids: [String]?
        var include_sub_issues: Bool

        func encode(to encoder: any Encoder) throws {
            enum Key: String, CodingKey {
                case statuses, priorities, assignees, include_no_assignee, creators, project_ids, include_no_project,
                    label_ids, relations, due_dates, today, negate, working_issue_ids, include_sub_issues
            }
            var c = encoder.container(keyedBy: Key.self)
            try c.encodeIfPresent(statuses, forKey: .statuses)
            try c.encodeIfPresent(priorities, forKey: .priorities)
            try c.encodeIfPresent(assignees, forKey: .assignees)
            try c.encodeIfPresent(include_no_assignee, forKey: .include_no_assignee)
            try c.encodeIfPresent(creators, forKey: .creators)
            try c.encodeIfPresent(project_ids, forKey: .project_ids)
            try c.encodeIfPresent(include_no_project, forKey: .include_no_project)
            try c.encodeIfPresent(label_ids, forKey: .label_ids)
            try c.encodeIfPresent(relations, forKey: .relations)
            try c.encodeIfPresent(due_dates, forKey: .due_dates)
            try c.encodeIfPresent(today, forKey: .today)
            try c.encodeIfPresent(negate, forKey: .negate)
            // Present-but-empty is meaningful here: nothing is running, so nothing matches.
            try c.encodeIfPresent(working_issue_ids, forKey: .working_issue_ids)
            try c.encode(include_sub_issues, forKey: .include_sub_issues)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch scope {
        case .workspace: try c.encode(ScopeBody(kind: "workspace"), forKey: .scope)
        case .project(let id): try c.encode(ScopeBody(kind: "project", project_id: id), forKey: .scope)
        }
        func nonEmpty<T>(_ values: [T]) -> [T]? { values.isEmpty ? nil : values }
        var projectIDs = filters.projectIDs
        var includeNoProject = filters.includeNoProject
        var negations = filters.effectiveNegations
        if case .project = scope {
            // The scope already fixes the project.
            projectIDs = []
            includeNoProject = false
            negations.removeAll { $0 == .project }
        }
        let body = FiltersBody(
            statuses: nonEmpty(filters.statuses.map(\.rawValue)),
            priorities: nonEmpty(filters.priorities.map(\.rawValue)),
            assignees: nonEmpty(filters.assignees),
            include_no_assignee: filters.includeNoAssignee ? true : nil,
            creators: nonEmpty(filters.creators),
            project_ids: nonEmpty(projectIDs),
            include_no_project: includeNoProject ? true : nil,
            label_ids: nonEmpty(filters.labelIDs),
            relations: nonEmpty(filters.relations.map(\.rawValue)),
            due_dates: nonEmpty(filters.dueDates.map(\.rawValue)),
            today: filters.dueDates.isEmpty ? nil : today,
            negate: nonEmpty(negations.map(\.tableField)),
            working_issue_ids: filters.agentRunning ? (workingIssueIDs ?? []) : nil,
            include_sub_issues: includeSubIssues)
        try c.encode(body, forKey: .filters)
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            try c.encode(search, forKey: .search)
        }
        try c.encode(SortBody(field: sortField.rawValue, direction: ascending ? "asc" : "desc"), forKey: .sort)
    }

    /// Today as the server expects it for due-date buckets, in the viewer's time zone.
    public static func todayString(_ date: Date = .now, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }
}

/// One status column of a grouped issue query.
public struct IssueTableGroup: Decodable, Hashable, Sendable {
    public struct Value: Decodable, Hashable, Sendable {
        public var kind: String
        public var status: String?
    }

    /// Opaque key to pass back to `/table/rows`.
    public var key: String
    public var value: Value
    public var count: Int

    public init(key: String, value: Value, count: Int) {
        self.key = key
        self.value = value
        self.count = count
    }

    public var status: IssueStatus? { value.status.map(IssueStatus.init(rawValue:)) }
}

public struct IssueTableGroupsResponse: Decodable, Sendable {
    public var total: Int
    public var groups: [IssueTableGroup]
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case total, groups
        case nextCursor = "next_cursor"
    }
}

public struct IssueTableRowsResponse: Decodable, Sendable {
    public struct Row: Decodable, Sendable {
        public var issue: Issue
        public var directChildCount: Int?

        enum CodingKeys: String, CodingKey {
            case issue
            case directChildCount = "direct_child_count"
        }
    }

    public var total: Int
    public var rows: [Row]
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case total, rows
        case nextCursor = "next_cursor"
    }
}
