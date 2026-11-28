import Foundation

/// An actor a filter matches: a member (by user ID), an agent or a squad.
public struct ActorFilter: Codable, Hashable, Sendable {
    public var type: ActorType
    public var id: String

    public init(type: ActorType, id: String) {
        self.type = type
        self.id = id
    }

    public init(_ ref: ActorRef) { self.init(type: ref.type, id: ref.id) }

    public var ref: ActorRef { ActorRef(type: type, id: id) }
}

/// Relative due-date buckets. They resolve against the viewer's calendar day.
public struct DueDateBucket: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let overdue: DueDateBucket = "overdue"
    public static let today: DueDateBucket = "today"
    public static let thisWeek: DueDateBucket = "this_week"
    public static let next7Days: DueDateBucket = "next_7_days"
    public static let none: DueDateBucket = "none"

    public static let allCases: [DueDateBucket] = [.overdue, .today, .thisWeek, .next7Days, .none]
}

/// How the viewer relates to an issue. The built-in My Work and Subscribed views use these.
public struct IssueRelation: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let assigned: IssueRelation = "assigned"
    public static let created: IssueRelation = "created"
    public static let myAgents: IssueRelation = "my_agents"
    public static let subscribed: IssueRelation = "subscribed"
    public static let blocked: IssueRelation = "blocked"

    public static let allCases: [IssueRelation] = [.assigned, .created, .myAgents, .subscribed, .blocked]
}

/// A filter dimension that can be inverted ("is not"). Raw values are the
/// names the web app stores in a saved view's `negatedFilters`.
public enum IssueFilterDimension: String, CaseIterable, Sendable, Hashable {
    case status, priority, assignee, creator, project, projectStatus, label, relation, dueDate

    /// The field name in the issue-table query's `negate` list.
    var tableField: String {
        switch self {
        case .status: "statuses"
        case .priority: "priorities"
        case .assignee: "assignees"
        case .creator: "creators"
        case .project: "project_ids"
        case .projectStatus: "project_statuses"
        case .label: "label_ids"
        case .relation: "relations"
        case .dueDate: "due_dates"
        }
    }
}

/// The filters on an issue list, in the shape the web app saves in a view's
/// `query`. OR within a dimension, AND across dimensions.
public struct IssueFilters: Hashable, Sendable {
    public var statuses: [IssueStatus] = []
    public var priorities: [IssuePriority] = []
    public var assignees: [ActorFilter] = []
    public var includeNoAssignee = false
    public var creators: [ActorFilter] = []
    public var projectIDs: [String] = []
    public var includeNoProject = false
    /// The lifecycle status of the issue's project.
    public var projectStatuses: [ProjectStatus] = []
    public var labelIDs: [String] = []
    public var relations: [IssueRelation] = []
    public var dueDates: [DueDateBucket] = []
    public var negated: Set<IssueFilterDimension> = []
    /// Only issues an agent is working on right now.
    public var agentRunning = false
    /// Custom-property filters: definition ID to accepted values. OR within a
    /// property, AND across properties and with everything else.
    public var propertyFilters: [String: [FilterValue]] = [:]
    /// Advanced conditions (nested AND/OR), ANDed with everything above.
    /// Non-nil means the list is in advanced mode, even while the tree is empty.
    public var advanced: FilterGroup?

    public init() {}

    public func hasSelection(_ dimension: IssueFilterDimension) -> Bool {
        switch dimension {
        case .status: !statuses.isEmpty
        case .priority: !priorities.isEmpty
        case .assignee: !assignees.isEmpty || includeNoAssignee
        case .creator: !creators.isEmpty
        case .project: !projectIDs.isEmpty || includeNoProject
        case .projectStatus: !projectStatuses.isEmpty
        case .label: !labelIDs.isEmpty
        case .relation: !relations.isEmpty
        case .dueDate: !dueDates.isEmpty
        }
    }

    /// Negations that change the result, in canonical order. "Is not" with
    /// nothing selected is a UI state, not a filter.
    public var effectiveNegations: [IssueFilterDimension] {
        IssueFilterDimension.allCases.filter { negated.contains($0) && hasSelection($0) }
    }

    /// The same filters reduced to what they select, for comparisons: only
    /// negations that change the result, no empty property filters, and the
    /// tree without empty rows, ids or value order.
    public var normalized: IssueFilters {
        var copy = self
        copy.negated = Set(effectiveNegations)
        copy.propertyFilters = propertyFilters.filter { !$0.value.isEmpty }.mapValues { $0.sorted { $0.key < $1.key } }
        copy.advanced = advanced?.canonical
        return copy
    }

    /// Property filters that constrain something.
    public var activePropertyIDs: [String] { propertyFilters.keys.filter { propertyFilters[$0]?.isEmpty == false }.sorted() }

    /// How many dimensions, properties and conditions constrain the list, for a badge.
    public var activeCount: Int {
        IssueFilterDimension.allCases.filter(hasSelection).count + (agentRunning ? 1 : 0) + activePropertyIDs.count
            + (advanced?.activeConditionCount ?? 0)
    }

    /// Whether any property filter or condition tests a custom property.
    public var usesProperties: Bool {
        !activePropertyIDs.isEmpty || advanced?.conditions.contains { $0.field.propertyID != nil && !$0.values.isEmpty } == true
    }

    /// Whether any filter resolves against the viewer's calendar day.
    public var usesDueDates: Bool { !dueDates.isEmpty || advanced?.uses(.dimension(.dueDate)) == true }

    /// Whether the result depends on what the viewer subscribes to.
    public var usesSubscriptions: Bool {
        relations.contains(.subscribed) || advanced?.uses(.relation, value: IssueRelation.subscribed.rawValue) == true
    }

    /// Statuses the filters name positively, whose columns show even when hidden by default.
    public var namedStatuses: Set<IssueStatus> {
        var named = advanced?.namedStatuses ?? []
        if !negated.contains(.status) { named.formUnion(statuses) }
        return named
    }

    public var isEmpty: Bool { activeCount == 0 }

    /// The union of two filter sets, per dimension: a view's fixed condition
    /// plus whatever the person layered on top.
    public func merging(_ other: IssueFilters) -> IssueFilters {
        func union<T: Hashable>(_ a: [T], _ b: [T]) -> [T] {
            var seen = Set(a)
            return a + b.filter { seen.insert($0).inserted }
        }
        var merged = self
        merged.statuses = union(statuses, other.statuses)
        merged.priorities = union(priorities, other.priorities)
        merged.assignees = union(assignees, other.assignees)
        merged.includeNoAssignee = includeNoAssignee || other.includeNoAssignee
        merged.creators = union(creators, other.creators)
        merged.projectIDs = union(projectIDs, other.projectIDs)
        merged.includeNoProject = includeNoProject || other.includeNoProject
        merged.projectStatuses = union(projectStatuses, other.projectStatuses)
        merged.labelIDs = union(labelIDs, other.labelIDs)
        merged.relations = union(relations, other.relations)
        merged.dueDates = union(dueDates, other.dueDates)
        merged.negated = negated.union(other.negated)
        merged.agentRunning = agentRunning || other.agentRunning
        merged.propertyFilters = propertyFilters.merging(other.propertyFilters) { union($0, $1) }
        // Built-in views never carry a tree, so the person's own one applies.
        merged.advanced = other.advanced ?? advanced
        return merged
    }
}

// MARK: - Saved view `query` documents

extension IssueFilters {
    /// Reads a saved view's `query`. Values this client cannot represent are
    /// dropped, as the web app does, so they never widen or narrow the list by accident.
    public init(viewQuery query: [String: JSONValue]) {
        func strings(_ key: String) -> [String] {
            guard case .array(let values)? = query[key] else { return [] }
            return values.compactMap { if case .string(let s) = $0, !s.isEmpty { s } else { nil } }
        }
        func actors(_ key: String) -> [ActorFilter] {
            guard case .array(let values)? = query[key] else { return [] }
            return values.compactMap { value in
                guard let id = value["id"]?.stringValue, !id.isEmpty else { return nil }
                let type = ActorType(rawValue: value["type"]?.stringValue ?? "member")
                guard [.member, .agent, .squad].contains(type) else { return nil }
                return ActorFilter(type: type, id: id)
            }
        }
        func flag(_ key: String) -> Bool { query[key] == .bool(true) }

        statuses = strings("statusFilters").map(IssueStatus.init(rawValue:))
        priorities = strings("priorityFilters").map(IssuePriority.init(rawValue:)).filter(IssuePriority.allCases.contains)
        assignees = actors("assigneeFilters")
        includeNoAssignee = flag("includeNoAssignee")
        creators = actors("creatorFilters")
        projectIDs = strings("projectFilters")
        includeNoProject = flag("includeNoProject")
        projectStatuses = strings("projectStatusFilters").map(ProjectStatus.init(rawValue:)).filter(ProjectStatus.allCases.contains)
        labelIDs = strings("labelFilters")
        let knownRelations: [IssueRelation] = [.assigned, .created, .myAgents, .subscribed, .blocked]
        relations = strings("relationFilters").map(IssueRelation.init(rawValue:)).filter(knownRelations.contains)
        var buckets: [DueDateBucket] = []
        for bucket in strings("dueDateFilters").map(DueDateBucket.init(rawValue:))
        where DueDateBucket.allCases.contains(bucket) && !buckets.contains(bucket) {
            buckets.append(bucket)
        }
        dueDates = buckets
        negated = Set(strings("negatedFilters").compactMap(IssueFilterDimension.init(rawValue:)))
        agentRunning = flag("agentRunningFilter")
        if case .object(let properties)? = query["propertyFilters"] {
            for (id, raw) in properties where !id.isEmpty {
                guard case .array(let members) = raw else { continue }
                var seen: Set<String> = []
                let values = members.compactMap(FilterValue.init(json:)).filter { seen.insert($0.key).inserted }
                if !values.isEmpty { propertyFilters[id] = values }
            }
        }
        if let raw = query["advancedFilter"], let tree = FilterGroup(json: raw) {
            advanced = tree
            // Property filters are conditions in advanced mode; flat ones saved
            // next to a tree by an earlier web build fold in, as on the web.
            if !propertyFilters.isEmpty, let folded = tree.folding(propertyFilters: propertyFilters) {
                advanced = folded
                propertyFilters = [:]
            }
        }
    }

    /// Writes these filters into a saved view's `query`, keeping every key
    /// this client doesn't edit (idle and unread filters, the date range) intact.
    public func viewQuery(merging existing: [String: JSONValue] = [:]) -> [String: JSONValue] {
        var query = existing
        func set(_ key: String, _ values: [String]) { query[key] = .array(values.map(JSONValue.string)) }
        func set(_ key: String, _ actors: [ActorFilter]) {
            query[key] = .array(actors.map { .object(["type": .string($0.type.rawValue), "id": .string($0.id)]) })
        }
        set("statusFilters", statuses.map(\.rawValue))
        set("priorityFilters", priorities.map(\.rawValue))
        set("assigneeFilters", assignees)
        query["includeNoAssignee"] = .bool(includeNoAssignee)
        set("creatorFilters", creators)
        set("projectFilters", projectIDs)
        query["includeNoProject"] = .bool(includeNoProject)
        set("projectStatusFilters", projectStatuses.map(\.rawValue))
        set("labelFilters", labelIDs)
        set("relationFilters", relations.map(\.rawValue))
        set("dueDateFilters", dueDates.map(\.rawValue))
        // Dimensions this client doesn't edit keep their saved negation.
        let foreign = Self.foreignNegations(in: existing)
        set("negatedFilters", effectiveNegations.map(\.rawValue) + foreign)
        query["agentRunningFilter"] = .bool(agentRunning)
        query["propertyFilters"] = .object(
            propertyFilters.filter { !$0.value.isEmpty }.mapValues { .array($0.map(\.json)) })
        // The web saves the pruned tree, or null for none.
        query["advancedFilter"] = advanced?.pruned?.json ?? .null
        return query
    }

    /// Saved-view conditions the app keeps but cannot edit or evaluate.
    public static func unsupportedConditions(in query: [String: JSONValue]) -> [String] {
        var keys: [String] = []
        if query["agentIdleFilter"] == .bool(true) { keys.append("agentIdleFilter") }
        if query["unreadFilter"] == .bool(true) { keys.append("unreadFilter") }
        return keys
    }

    private static func foreignNegations(in query: [String: JSONValue]) -> [String] {
        guard case .array(let values)? = query["negatedFilters"] else { return [] }
        return values.compactMap(\.stringValue).filter { IssueFilterDimension(rawValue: $0) == nil }
    }
}

// MARK: - Display

/// Fields an issue list can be sorted by. Raw values are the web's `sortBy`
/// names, which the issue-table query also accepts.
public struct IssueSortField: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let position: IssueSortField = "position"
    public static let status: IssueSortField = "status"
    public static let priority: IssueSortField = "priority"
    public static let startDate: IssueSortField = "start_date"
    public static let dueDate: IssueSortField = "due_date"
    public static let createdAt: IssueSortField = "created_at"
    public static let updatedAt: IssueSortField = "updated_at"
    public static let title: IssueSortField = "title"

    /// The web's sort menu, in its order.
    public static let allCases: [IssueSortField] = [.position, .status, .priority, .startDate, .dueDate, .createdAt, .updatedAt, .title]

    /// Dates of change read newest first; everything else ascending.
    public var defaultAscending: Bool { self != .createdAt && self != .updatedAt }
}

public enum IssueLayout: String, CaseIterable, Sendable, Hashable {
    case list, board
}

/// How an issue list is presented, in the shape the web app saves in a view's `display`.
public struct IssueDisplay: Hashable, Sendable {
    public var layout: IssueLayout = .list
    public var sortField: IssueSortField = .updatedAt
    public var ascending = false
    public var showSubIssues = true

    public init() {}

    public init(viewDisplay display: [String: JSONValue]) {
        if let mode = display["viewMode"]?.stringValue { layout = mode == "board" ? .board : .list }
        if let sort = display["sortBy"]?.stringValue {
            let field = IssueSortField(rawValue: sort)
            if IssueSortField.allCases.contains(field) {
                sortField = field
                ascending = field.defaultAscending
            }
        }
        if let direction = display["sortDirection"]?.stringValue { ascending = direction == "asc" }
        if case .bool(let value)? = display["showSubIssues"] { showSubIssues = value }
    }

    /// Writes into a saved view's `display`, keeping keys this client doesn't
    /// edit. A table or gantt view keeps its mode when this client shows it as a list.
    public func viewDisplay(merging existing: [String: JSONValue] = [:]) -> [String: JSONValue] {
        var display = existing
        let savedMode = existing["viewMode"]?.stringValue
        if layout == .board || savedMode == nil || savedMode == "board" { display["viewMode"] = .string(layout.rawValue) }
        display["sortBy"] = .string(sortField.rawValue)
        display["sortDirection"] = .string(ascending ? "asc" : "desc")
        display["showSubIssues"] = .bool(showSubIssues)
        return display
    }
}
