import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Answers through a closure that sees the whole request, for endpoints
/// whose response depends on the body (the issue-table query).
final class HandlerTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (Int, String)
    private let lock = NSLock()
    private var handler: Handler
    private var log: [URLRequest] = []

    init(_ handler: @escaping Handler) { self.handler = handler }

    var requests: [URLRequest] { lock.withLock { log } }

    func setHandler(_ handler: @escaping Handler) { lock.withLock { self.handler = handler } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let handler = lock.withLock { () -> Handler in
            log.append(request)
            return self.handler
        }
        let (status, body) = handler(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

extension URLRequest {
    var route: String { "\(httpMethod ?? "GET") \(url?.path ?? "")" }
}

enum WorkFixtures {
    static func issue(_ id: String, status: String, title: String? = nil) -> String {
        #"{"id":"\#(id)","workspace_id":"ws-1","number":1,"identifier":"ACME-\#(id)","title":"\#(title ?? id)","status":"\#(status)","priority":"none","creator_type":"member","creator_id":"u1","created_at":"2026-11-20T09:00:00Z","updated_at":"2026-11-28T09:00:00Z"}"#
    }

    static func rows(_ ids: [String], status: String, total: Int, next: String? = nil) -> String {
        let rows = ids.map { #"{"issue":\#(issue($0, status: status)),"direct_child_count":0}"# }.joined(separator: ",")
        let cursor = next.map { "\"\($0)\"" } ?? "null"
        return
            #"{"query_fingerprint":"f","group_key":"status:\#(status)","parent_id":null,"total":\#(total),"rows":[\#(rows)],"branch_total":\#(ids.count),"next_cursor":\#(cursor)}"#
    }

    static let groups = #"""
        {"query_fingerprint":"f","total":4,"next_cursor":null,"groups":[
         {"key":"status:todo","value":{"kind":"status","status":"todo"},"count":3},
         {"key":"status:done","value":{"kind":"status","status":"done"},"count":0},
         {"key":"status:cancelled","value":{"kind":"status","status":"cancelled"},"count":1}]}
        """#
}

@Suite("Work tab: filters and queries")
struct IssueFilterTests {
    /// A saved view's `query` exactly as the web app writes it.
    static let webQuery: [String: JSONValue] = {
        let json = #"""
            {"statusFilters":["todo","qa"],"priorityFilters":["high","bogus"],
             "assigneeFilters":[{"type":"agent","id":"ag1"},{"type":"robot","id":"x"}],"includeNoAssignee":true,
             "creatorFilters":[{"type":"member","id":"u1"}],"projectFilters":["p1"],"includeNoProject":false,
             "labelFilters":["l1"],"relationFilters":["assigned","nope"],"dueDateFilters":["overdue","overdue","someday"],
             "negatedFilters":["label","projectStatus"],"agentRunningFilter":false,
             "advancedFilter":{"type":"group","id":"g","match":"all","children":[]},"propertyFilters":{"prop-1":["a"]},
             "unreadFilter":true,"dateFilter":{"field":"created_at"}}
            """#
        return try! JSONDecoder().decode([String: JSONValue].self, from: Data(json.utf8))
    }()

    @Test func readsTheWebQueryAndDropsWhatItCannotRepresent() {
        let filters = IssueFilters(viewQuery: Self.webQuery)
        #expect(filters.statuses == ["todo", "qa"])
        #expect(filters.priorities == [.high])
        #expect(filters.assignees == [ActorFilter(type: .agent, id: "ag1")])
        #expect(filters.includeNoAssignee)
        #expect(filters.creators == [ActorFilter(type: .member, id: "u1")])
        #expect(filters.relations == [.assigned])
        #expect(filters.dueDates == [.overdue])
        #expect(filters.negated == [.label, .projectStatus])
        #expect(filters.effectiveNegations == [.label])
        // The flat property filter saved next to a tree folds into it, as on the web.
        #expect(filters.propertyFilters.isEmpty)
        #expect(filters.advanced?.id == "g")
        #expect(filters.advanced?.conditions.map(\.field) == [.property("prop-1")])
        #expect(filters.advanced?.conditions.first?.values == [.value("a")])
        // Eight dimensions plus one condition.
        #expect(filters.activeCount == 9)
        #expect(IssueFilters.unsupportedConditions(in: Self.webQuery) == ["unreadFilter"])
    }

    @Test func writingBackKeepsKeysThisClientDoesNotEdit() {
        var filters = IssueFilters(viewQuery: Self.webQuery)
        filters.labelIDs = []
        let written = filters.viewQuery(merging: Self.webQuery)
        #expect(written["unreadFilter"] == .bool(true))
        #expect(written["dateFilter"] == Self.webQuery["dateFilter"])
        #expect(written["propertyFilters"] == .object([:]))
        #expect(written["advancedFilter"]?["children"]?.arrayCount == 1)
        // Label and project status have no values, so their negations are dropped.
        #expect(written["negatedFilters"] == .array([]))
        #expect(written["labelFilters"] == .array([]))
        #expect(IssueFilters(viewQuery: written).normalized == filters.normalized)
    }

    @Test func displayRoundTripsAndKeepsTableModes() {
        let saved: [String: JSONValue] = ["viewMode": "table", "sortBy": "priority", "sortDirection": "desc", "grouping": "status"]
        var display = IssueDisplay(viewDisplay: saved)
        #expect(display.layout == .list)
        #expect(display.sortField == .priority)
        #expect(!display.ascending)
        let written = display.viewDisplay(merging: saved)
        #expect(written["viewMode"] == "table")
        #expect(written["grouping"] == "status")
        display.layout = .board
        #expect(display.viewDisplay(merging: saved)["viewMode"] == "board")
        #expect(IssueDisplay(viewDisplay: [:]) == IssueDisplay())
    }

    @Test func tableQueryEncodesLikeTheWeb() throws {
        var filters = IssueFilters()
        filters.statuses = [.todo]
        filters.assignees = [ActorFilter(type: .member, id: "u1")]
        filters.labelIDs = ["l1"]
        filters.negated = [.label, .priority]
        filters.dueDates = [.thisWeek]
        var display = IssueDisplay()
        display.sortField = .dueDate
        display.ascending = true
        display.showSubIssues = false
        let query = IssueTableQuery(filters: filters, search: "  crash ", display: display, today: "2026-11-28")
        let json = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(query))

        #expect(json["scope"] == .object(["kind": "workspace"]))
        #expect(json["search"] == "crash")
        #expect(json["sort"] == .object(["field": "due_date", "direction": "asc"]))
        let f = try #require(json["filters"])
        #expect(f["statuses"] == .array(["todo"]))
        #expect(f["assignees"] == .array([.object(["type": "member", "id": "u1"])]))
        // Priority has no values, so its "is not" changes nothing and is not sent.
        #expect(f["negate"] == .array(["label_ids"]))
        #expect(f["due_dates"] == .array(["this_week"]))
        #expect(f["today"] == "2026-11-28")
        #expect(f["include_sub_issues"] == .bool(false))
        #expect(f["working_issue_ids"] == nil)
        #expect(f["priorities"] == nil)
    }

    @Test func runningFilterWithNothingRunningMatchesNothing() throws {
        var filters = IssueFilters()
        filters.agentRunning = true
        let json = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(IssueTableQuery(filters: filters)))
        #expect(json["filters"]?["working_issue_ids"] == .array([]))
    }

    @Test func projectScopeOwnsTheProjectDimension() throws {
        var filters = IssueFilters()
        filters.projectIDs = ["other"]
        filters.negated = [.project]
        let json = try JSONDecoder().decode(
            JSONValue.self, from: JSONEncoder().encode(IssueTableQuery(scope: .project(id: "p1"), filters: filters)))
        #expect(json["scope"] == .object(["kind": "project", "project_id": "p1"]))
        #expect(json["filters"]?["project_ids"] == nil)
        #expect(json["filters"]?["negate"] == nil)
    }

    @Test func builtInViewsMatchTheWebDefinitions() {
        #expect(BuiltinIssueView.allIssues.baseFilters.isEmpty)
        #expect(BuiltinIssueView.myWork.baseFilters.relations == [.assigned, .myAgents])
        #expect(BuiltinIssueView.working.baseFilters.agentRunning)
        #expect(BuiltinIssueView.subscribed.baseFilters.relations == [.subscribed])
        var extra = IssueFilters()
        extra.relations = [.subscribed, .created]
        #expect(BuiltinIssueView.myWork.baseFilters.merging(extra).relations == [.assigned, .myAgents, .subscribed, .created])
    }

    @Test func todayUsesTheViewersCalendarDay() throws {
        let date = try #require(MulticaDateParser.parse("2026-11-28T23:30:00Z"))
        #expect(IssueTableQuery.todayString(date, timeZone: TimeZone(identifier: "UTC")!) == "2026-11-28")
        #expect(IssueTableQuery.todayString(date, timeZone: TimeZone(identifier: "Asia/Tokyo")!) == "2026-11-29")
    }
}

@MainActor
@Suite("Work tab: stores")
struct WorkStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    static func tableHandler(todoPages: [String?: String]) -> HandlerTransport.Handler {
        { request in
            switch request.route {
            case "POST /api/issues/table/groups": return (200, WorkFixtures.groups)
            case "POST /api/issues/table/rows":
                let body = request.jsonBody
                let key = body?["group_key"]?.stringValue
                let cursor = body?["page"]?["cursor"]?.stringValue
                switch key {
                case "status:todo": return (200, todoPages[cursor] ?? WorkFixtures.rows([], status: "todo", total: 3))
                case "status:done": return (200, WorkFixtures.rows([], status: "done", total: 0))
                default: return (200, WorkFixtures.rows(["c1"], status: "cancelled", total: 1))
                }
            case "GET /api/working-agents":
                return (200, #"[{"id":"ag1","name":"A","running_task_count":2,"issue_ids":["t1","t1","t3"]}]"#)
            default: return (404, #"{"message":"no route"}"#)
            }
        }
    }

    @Test func loadsColumnsWithServerCountsAndPagesEachOne() async throws {
        let transport = HandlerTransport(
            Self.tableHandler(todoPages: [
                nil: WorkFixtures.rows(["t1", "t2"], status: "todo", total: 3, next: "c2"),
                "c2": WorkFixtures.rows(["t2", "t3"], status: "todo", total: 3),
            ]))
        let store = IssueBoardStore(api: APIClient(server: server, transport: transport))
        store.pageSize = 2
        await store.refresh()

        let statuses = IssueStatus.builtInOrder.map(IssueStatusDefinition.builtIn)
        #expect(store.visibleColumns(statuses: statuses).map(\.status) == [.todo, .done])
        #expect(store.totalCount(statuses: statuses) == 3)
        store.showClosed = true
        #expect(store.visibleColumns(statuses: statuses).map(\.status) == [.todo, .done, .cancelled])

        let todo = try #require(store.state.value?.first)
        #expect(todo.issues.map(\.id) == ["t1", "t2"])
        #expect(todo.hasMore)
        await store.loadMore(todo)
        let loaded = try #require(store.state.value?.first)
        #expect(loaded.issues.map(\.id) == ["t1", "t2", "t3"])
        #expect(!loaded.hasMore)

        let rowRequests = transport.requests.filter { $0.route == "POST /api/issues/table/rows" }
        #expect(rowRequests.allSatisfy { $0.jsonBody?["page"]?["limit"] == .number(2) })
        #expect(rowRequests.last?.jsonBody?["page"]?["cursor"] == "c2")
    }

    @Test func workingViewSendsTheRunningIssues() async throws {
        let transport = HandlerTransport(Self.tableHandler(todoPages: [:]))
        let store = IssueBoardStore(api: APIClient(server: server, transport: transport), baseFilters: BuiltinIssueView.working.baseFilters)
        await store.refresh()
        let groups = try #require(transport.requests.first { $0.route == "POST /api/issues/table/groups" })
        #expect(groups.jsonBody?["query"]?["filters"]?["working_issue_ids"] == .array(["t1", "t3"]))
        #expect(groups.jsonBody?["group"] == .object(["kind": "status"]))
        // Base filters are fixed: they never show up as the person's own filters.
        #expect(store.filters.isEmpty)
    }

    @Test func realtimePatchesEditsThatDoNotMoveTheIssueAndReloadsOtherwise() async throws {
        let transport = HandlerTransport(
            Self.tableHandler(todoPages: [nil: WorkFixtures.rows(["t1"], status: "todo", total: 1)]))
        var display = IssueDisplay()
        display.sortField = .priority
        let store = IssueBoardStore(api: APIClient(server: server, transport: transport), display: display)
        await store.refresh()
        let before = transport.requests.count

        let renamed = WorkFixtures.issue("t1", status: "todo", title: "Renamed")
        await store.apply(RealtimeEvent(type: "issue:updated", payloadData: Data(#"{"issue":\#(renamed)}"#.utf8)))
        #expect(store.state.value?.first?.issues.first?.title == "Renamed")
        #expect(transport.requests.count == before)

        let moved = WorkFixtures.issue("t1", status: "done")
        await store.apply(RealtimeEvent(type: "issue:updated", payloadData: Data(#"{"issue":\#(moved)}"#.utf8)))
        #expect(transport.requests.count > before)
    }

    @Test func savedViewUpdatesSendTheRevisionAndKeepForeignConditions() async throws {
        let viewJSON = #"""
            {"id":"v1","workspace_id":"ws-1","owner_id":"u1","name":"Bugs","scope_type":"workspace","visibility":"private",
             "definition_version":1,"query":{"labelFilters":["l2"],"unreadFilter":true},"display":{"viewMode":"board"},
             "revision":4,"created_at":"2026-11-28T09:00:00Z","updated_at":"2026-11-28T09:00:00Z"}
            """#
        let transport = HandlerTransport { request in
            switch request.route {
            case "GET /api/issue-views": (200, "[\(viewJSON)]")
            case "PATCH /api/issue-views/v1": (200, viewJSON.replacingOccurrences(of: #""revision":4"#, with: #""revision":5"#))
            case "POST /api/issue-views": (201, viewJSON.replacingOccurrences(of: #""id":"v1""#, with: #""id":"v2""#))
            case "DELETE /api/issue-views/v1": (204, "")
            default: (404, "{}")
            }
        }
        let store = SavedViewsStore(api: APIClient(server: server, transport: transport), userID: "u1")
        await store.refresh()
        let view = try #require(store.views.first)
        #expect(store.canEdit(view))
        #expect(view.issueDisplay.layout == .board)
        #expect(view.filters.labelIDs == ["l2"])
        #expect(view.unsupportedConditions == ["unreadFilter"])

        var filters = view.filters
        filters.priorities = [.urgent]
        let updated = try await store.update(view, name: " Urgent bugs ", filters: filters)
        #expect(updated.revision == 5)
        let patch = try #require(transport.requests.last?.jsonBody)
        #expect(patch["expected_revision"] == .number(4))
        #expect(patch["name"] == "Urgent bugs")
        #expect(patch["query"]?["unreadFilter"] == .bool(true))
        #expect(patch["query"]?["advancedFilter"] == .null)
        #expect(patch["query"]?["priorityFilters"] == .array(["urgent"]))
        #expect(patch["display"] == nil)

        _ = try await store.create(name: "Copy", visibility: .workspace, filters: filters, display: IssueDisplay())
        let create = try #require(transport.requests.last?.jsonBody)
        #expect(create["scope_type"] == "workspace")
        #expect(create["visibility"] == "workspace")
        #expect(create["definition_version"] == .number(1))
        #expect(store.views.map(\.id) == ["v1", "v2"])

        try await store.delete(view)
        #expect(store.views.map(\.id) == ["v2"])
    }

    @Test func pinsAreOptimisticRollBackAndReorder() async throws {
        let transport = HandlerTransport { request in
            switch request.route {
            case "GET /api/pins":
                (
                    200,
                    #"[{"id":"pin1","workspace_id":"ws-1","user_id":"u1","item_type":"view","item_id":"v1","position":1,"created_at":"2026-11-28T09:00:00Z"},{"id":"pin2","item_type":"project","item_id":"p1","position":2}]"#
                )
            case "POST /api/pins": (500, #"{"message":"nope"}"#)
            case "PUT /api/pins/reorder": (204, "")
            default: (404, "{}")
            }
        }
        let store = PinsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(transport.requests.first?.url?.query == "include=view")
        #expect(store.isPinned(.view, "v1"))

        await store.pin(.issue, "i1")
        #expect(!store.isPinned(.issue, "i1"))
        #expect(store.lastError == "nope")

        await store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(store.sortedPins.map(\.id) == ["pin2", "pin1"])
        let body = try #require(transport.requests.last?.jsonBody)
        #expect(body["items"] == .array([.object(["id": "pin2", "position": 1]), .object(["id": "pin1", "position": 2])]))
    }

    @Test func searchDecodesSnippetsAndRemembersRecentSearches() async throws {
        let hit =
            WorkFixtures.issue("i1", status: "todo").dropLast() + #","match_source":"comment","matched_comment_snippet":"…the crash…"}"#
        let transport = HandlerTransport { request in
            switch request.route {
            case "GET /api/issues/search": (200, #"{"issues":[\#(hit)]}"#)
            case "GET /api/projects/search": (500, "{}")
            default: (404, "{}")
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "search-\(UUID().uuidString)"))
        let store = SearchStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1", defaults: defaults)
        store.text = " crash "
        await store.search()
        let results = try #require(store.state.value)
        #expect(results.issues.first?.matchSource == .comment)
        #expect(results.issues.first?.snippet == "…the crash…")
        #expect(results.projects.isEmpty)
        let query = transport.requests.first { $0.route == "GET /api/issues/search" }?.url?.query ?? ""
        #expect(query.contains("q=crash") && query.contains("include_closed=true"))

        for term in ["a", "b", "crash", "c", "d", "e", "f", "g", "h", "i", "j", "CRASH"] { store.remember(term) }
        #expect(store.recentSearches.first == "CRASH")
        #expect(store.recentSearches.count == SearchStore.maxRecentSearches)
        #expect(store.recentSearches.filter { $0.lowercased() == "crash" }.count == 1)
        let reloaded = SearchStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1", defaults: defaults)
        #expect(reloaded.recentSearches == store.recentSearches)
        reloaded.clearRecents()
        #expect(reloaded.recentSearches.isEmpty)
    }
}
