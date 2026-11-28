import Foundation
import Observation

/// One status column: the full server count and the rows loaded so far.
public struct IssueColumn: Identifiable, Hashable, Sendable {
    public var groupKey: String
    public var status: IssueStatus
    public var count: Int
    public var issues: [Issue]
    public var nextCursor: String?

    public var id: String { groupKey }
    public var hasMore: Bool { nextCursor != nil }

    public init(groupKey: String, status: IssueStatus, count: Int, issues: [Issue] = [], nextCursor: String? = nil) {
        self.groupKey = groupKey
        self.status = status
        self.count = count
        self.issues = issues
        self.nextCursor = nextCursor
    }
}

/// An issue list or board backed by the server's issue-table query, the same
/// one the web app uses: the server filters, sorts, counts and pages, so the
/// result matches the web for the same view. Each status column pages on its own.
@MainActor
@Observable
public final class IssueBoardStore {
    public private(set) var state: LoadState<[IssueColumn]> = .idle
    /// The view's fixed condition (a built-in view's, or none). Not shown as removable filters.
    public let baseFilters: IssueFilters
    /// Filters the person set on top of the base.
    public var filters: IssueFilters
    public var display: IssueDisplay
    public var search = ""
    /// Shows statuses in the closed category (Cancelled), which the web hides by default.
    public var showClosed = false
    public private(set) var loadingMore: Set<String> = []
    public let scope: IssueTableQuery.Scope
    /// The workspace's active custom properties, for the condition builder
    /// and to leave out filters on archived ones. Nil until loaded.
    public private(set) var properties: [IssueProperty]?

    /// Rows fetched per column page.
    public var pageSize = 50

    private let api: APIClient
    private var generation = 0

    public init(
        api: APIClient, scope: IssueTableQuery.Scope = .workspace, baseFilters: IssueFilters = IssueFilters(),
        filters: IssueFilters = IssueFilters(), display: IssueDisplay = IssueDisplay()
    ) {
        self.api = api
        self.scope = scope
        self.baseFilters = baseFilters
        self.filters = filters
        self.display = display
    }

    public var effectiveFilters: IssueFilters { baseFilters.merging(filters) }

    public struct QueryKey: Hashable, Sendable {
        var filters: IssueFilters
        var display: IssueDisplay
        var search: String
    }

    /// Changes when anything that decides the result changes; screens reload on it.
    public var queryKey: QueryKey {
        QueryKey(filters: effectiveFilters.normalized, display: display, search: search.trimmingCharacters(in: .whitespaces))
    }

    /// Columns to show, in workflow order, without hidden statuses. A closed
    /// status the filters ask for by name still shows, so its rows have somewhere to land.
    public func visibleColumns(statuses: [IssueStatusDefinition]) -> [IssueColumn] {
        let columns = state.value ?? []
        guard !showClosed else { return columns }
        let named = effectiveFilters.namedStatuses
        return columns.filter { column in
            if named.contains(column.status) { return true }
            let category = statuses.first { $0.key == column.status }?.category ?? IssueStatusDefinition.builtIn(column.status).category
            return category != .closed
        }
    }

    public func totalCount(statuses: [IssueStatusDefinition]) -> Int {
        visibleColumns(statuses: statuses).reduce(0) { $0 + $1.count }
    }

    public func makeQuery() async throws -> IssueTableQuery {
        let filters = effectiveFilters
        var working: [String]?
        if filters.agentRunning {
            working = try await api.workingAgents(type: .issue).flatMap(\.issueIDs)
        }
        if filters.usesProperties, properties == nil { await loadProperties() }
        return IssueTableQuery(
            scope: scope, filters: filters, search: search, display: display, today: IssueTableQuery.todayString(),
            workingIssueIDs: working.map(Self.unique), activePropertyIDs: properties.map { Set($0.map(\.id)) })
    }

    /// Loads the property catalog. A failure keeps the previous one (or none,
    /// which sends property filters unchanged rather than dropping them).
    public func loadProperties() async {
        guard let catalog = try? await api.properties() else { return }
        properties = catalog.filter { !$0.archived }.sorted { $0.position < $1.position }
    }

    /// An active property by ID.
    public func property(id: String) -> IssueProperty? { properties?.first { $0.id == id } }

    /// Reloads counts and the first page of every column.
    public func refresh() async {
        generation += 1
        let current = generation
        if state.value == nil { state = .loading }
        do {
            let query = try await makeQuery()
            let groups = try await api.issueTableStatusGroups(query).groups
            let columns = try await withThrowingTaskGroup(of: (Int, IssueTableRowsResponse).self) { group in
                for (index, column) in groups.enumerated() {
                    let key = column.key
                    let limit = pageSize
                    group.addTask { [api] in (index, try await api.issueTableRows(query, statusGroupKey: key, limit: limit)) }
                }
                var pages: [Int: IssueTableRowsResponse] = [:]
                for try await (index, page) in group { pages[index] = page }
                return groups.enumerated().map { index, group in
                    IssueColumn(
                        groupKey: group.key, status: group.status ?? IssueStatus(rawValue: group.key), count: group.count,
                        issues: pages[index]?.rows.map(\.issue) ?? [], nextCursor: pages[index]?.nextCursor)
                }
            }
            guard current == generation else { return }
            loadingMore = []
            state = .loaded(columns)
        } catch is CancellationError {
        } catch {
            guard current == generation else { return }
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Loads the next page of one column.
    public func loadMore(_ column: IssueColumn) async {
        guard let cursor = column.nextCursor, !loadingMore.contains(column.id) else { return }
        let current = generation
        loadingMore.insert(column.id)
        defer { loadingMore.remove(column.id) }
        do {
            let query = try await makeQuery()
            let page = try await api.issueTableRows(query, statusGroupKey: column.groupKey, limit: pageSize, cursor: cursor)
            guard current == generation, var columns = state.value, let index = columns.firstIndex(where: { $0.id == column.id })
            else { return }
            let known = Set(columns[index].issues.map(\.id))
            columns[index].issues += page.rows.map(\.issue).filter { !known.contains($0.id) }
            columns[index].nextCursor = page.nextCursor
            columns[index].count = max(page.total, columns[index].issues.count)
            state = .loaded(columns)
        } catch {
            // Keep what is loaded; scrolling to the end again retries.
        }
    }

    /// Issue changes can move rows between columns or out of the filter, so
    /// they reload; an edit that keeps the issue where it is patches in place.
    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "issue:updated":
            if let issue = event.decodePayload(Issue.self, at: "issue"), patch(issue) { return }
            await refresh()
        case "issue:created", "issue:deleted", "issue_labels:changed":
            await refresh()
        case "issue_properties:changed":
            if effectiveFilters.usesProperties || display.sortField.rawValue.hasPrefix(FilterField.propertyPrefix) { await refresh() }
        case "property:created", "property:updated", "property:deleted":
            await loadProperties()
            if effectiveFilters.usesProperties { await refresh() }
        case "task:queued", "task:dispatch", "task:running", "task:completed", "task:failed", "task:cancelled":
            if effectiveFilters.agentRunning { await refresh() }
        case "subscriber:added", "subscriber:removed":
            if effectiveFilters.usesSubscriptions { await refresh() }
        default:
            break
        }
    }

    /// Replaces an issue in place when only fields that can't affect its
    /// column, membership or order changed. Returns whether it did.
    @discardableResult
    public func patch(_ issue: Issue) -> Bool {
        guard var columns = state.value else { return false }
        for (columnIndex, column) in columns.enumerated() {
            guard let index = column.issues.firstIndex(where: { $0.id == issue.id }) else { continue }
            let old = column.issues[index]
            let sortValueUnchanged =
                switch display.sortField {
                case .title: old.title == issue.title
                case .dueDate: old.dueDate == issue.dueDate
                case .startDate: old.startDate == issue.startDate
                case .position: old.position == issue.position
                case .updatedAt: false
                default: true
                }
            guard filters.isEmpty, baseFilters.isEmpty, search.isEmpty, old.status == issue.status,
                old.priority == issue.priority, old.parentIssueID == issue.parentIssueID, sortValueUnchanged
            else { return false }
            columns[columnIndex].issues[index] = issue
            state = .loaded(columns)
            return true
        }
        return false
    }

    /// Adopts a saved view's filters and display.
    public func load(view: SavedIssueView) {
        filters = view.filters
        display = view.issueDisplay
    }

    /// Whether the live filters or display differ from what the view saves.
    public func differs(from view: SavedIssueView) -> Bool {
        filters.normalized != view.filters.normalized || display != view.issueDisplay
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }
    }
}
