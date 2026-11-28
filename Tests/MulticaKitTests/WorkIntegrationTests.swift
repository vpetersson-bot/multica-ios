import Foundation
import Testing

@testable import MulticaKit

/// The Work tab against a real server: seeds a fresh workspace, then checks
/// that each filter returns exactly the issues it should, that the issue-table
/// query agrees with the plain issue list for the same criteria, and that saved
/// views, pins and search round-trip.
@MainActor
@Suite("Work tab integration", .enabled(if: Integration.isConfigured), .serialized)
struct WorkIntegrationTests {
    struct Seed {
        var api: APIClient
        var me: User
        var byTitle: [String: MulticaKit.Issue]

        func ids(_ titles: String...) -> Set<String> { Set(titles.compactMap { byTitle[$0]?.id }) }
    }

    static func seed() async throws -> Seed {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let me = try await api.me()
        let mine = ActorRef(type: .member, id: me.id)
        let specs: [(String, IssueStatus, IssuePriority, ActorRef?, String?)] = [
            ("alpha todo high mine overdue", .todo, .high, mine, "2020-01-01"),
            ("bravo todo low", .todo, .low, nil, nil),
            ("charlie todo high", .todo, .high, nil, "2099-01-01"),
            ("delta in progress mine", .inProgress, .urgent, mine, nil),
            ("echo done", .done, .high, mine, nil),
            ("foxtrot cancelled", .cancelled, .none, nil, nil),
        ]
        var byTitle: [String: MulticaKit.Issue] = [:]
        for (title, status, priority, assignee, due) in specs {
            let issue = try await api.createIssue(
                CreateIssueRequest(title: title, status: status, priority: priority, assignee: assignee, dueDate: due))
            byTitle[String(title.split(separator: " ")[0])] = issue
        }
        return Seed(api: api, me: me, byTitle: byTitle)
    }

    /// Every issue the board shows for `filters`, across all columns and pages.
    static func boardIDs(_ seed: Seed, _ filters: IssueFilters, search: String = "", pageSize: Int = 50) async throws
        -> (ids: Set<String>, counts: [IssueStatus: Int])
    {
        let store = IssueBoardStore(api: seed.api, filters: filters)
        store.search = search
        store.pageSize = pageSize
        store.showClosed = true
        await store.refresh()
        var columns = try #require(store.state.value, "board failed: \(store.state.errorMessage ?? "")")
        for column in columns where column.hasMore {
            var current = column
            while current.hasMore {
                await store.loadMore(current)
                current = try #require(store.state.value?.first { $0.id == column.id })
            }
        }
        columns = store.state.value ?? []
        for column in columns { #expect(column.issues.count == column.count, "\(column.status) count") }
        return (Set(columns.flatMap(\.issues).map(\.id)), Dictionary(columns.map { ($0.status, $0.count) }, uniquingKeysWith: +))
    }

    @Test func filtersReturnExactlyTheMatchingIssues() async throws {
        let seed = try await Self.seed()
        var filters = IssueFilters()

        let all = try await Self.boardIDs(seed, filters)
        #expect(all.ids == seed.ids("alpha", "bravo", "charlie", "delta", "echo", "foxtrot"))
        #expect(all.counts[.todo] == 3)
        #expect(all.counts[.cancelled] == 1)

        filters.statuses = [.todo]
        filters.priorities = [.high]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("alpha", "charlie"))

        filters.negated = [.priority]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("bravo"))

        filters = IssueFilters()
        filters.assignees = [ActorFilter(type: .member, id: seed.me.id)]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("alpha", "delta", "echo"))
        filters.includeNoAssignee = true
        filters.statuses = [.todo]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("alpha", "bravo", "charlie"))

        filters = IssueFilters()
        filters.dueDates = [.overdue]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("alpha"))
        filters.dueDates = [.none]
        filters.statuses = [.todo]
        #expect(try await Self.boardIDs(seed, filters).ids == seed.ids("bravo"))

        // The built-in My Work view: assigned to me (or my agents).
        #expect(try await Self.boardIDs(seed, BuiltinIssueView.myWork.baseFilters).ids == seed.ids("alpha", "delta", "echo"))
        // Working: no agent runs anything in a fresh workspace.
        #expect(try await Self.boardIDs(seed, BuiltinIssueView.working.baseFilters).ids.isEmpty)

        #expect(try await Self.boardIDs(seed, IssueFilters(), search: "charlie").ids == seed.ids("charlie"))
    }

    @Test func columnsPageThroughLargeLists() async throws {
        let seed = try await Self.seed()
        var filters = IssueFilters()
        filters.statuses = [.todo]
        let paged = try await Self.boardIDs(seed, filters, pageSize: 1)
        #expect(paged.ids == seed.ids("alpha", "bravo", "charlie"))
    }

    @Test func tableQueryAgreesWithTheIssueList() async throws {
        let seed = try await Self.seed()
        var filters = IssueFilters()
        filters.priorities = [.high, .urgent]
        filters.assignees = [ActorFilter(type: .member, id: seed.me.id)]
        let board = try await Self.boardIDs(seed, filters).ids

        var list = IssueQuery()
        list.priorities = [.high, .urgent]
        list.assigneeIDs = [seed.me.id]
        list.limit = 100
        let listed = Set(try await seed.api.issues(list).issues.map(\.id))
        #expect(board == listed)
        #expect(board == seed.ids("alpha", "delta", "echo"))
    }

    @Test func savedViewsPinsAndSearchRoundTrip() async throws {
        let seed = try await Self.seed()
        let views = SavedViewsStore(api: seed.api, userID: seed.me.id)
        var filters = IssueFilters()
        filters.statuses = [.todo]
        var display = IssueDisplay()
        display.layout = .board
        display.sortField = .priority
        display.ascending = true

        let created = try await views.create(name: "Todo board", visibility: .workspace, filters: filters, display: display)
        #expect(created.filters == filters)
        #expect(created.issueDisplay == display)
        await views.refresh()
        #expect(views.view(id: created.id)?.name == "Todo board")

        filters.priorities = [.high]
        let updated = try await views.update(created, name: "High todos", filters: filters)
        #expect(updated.revision > created.revision)
        #expect(updated.filters == filters)
        #expect(updated.issueDisplay == display)
        await #expect(throws: APIError.self) { _ = try await views.update(created, name: "Stale") }

        let store = IssueBoardStore(api: seed.api)
        store.load(view: updated)
        #expect(!store.differs(from: updated))
        #expect(try await Self.boardIDs(seed, store.filters).ids == seed.ids("alpha", "charlie"))

        let pins = PinsStore(api: seed.api)
        await pins.pin(.view, updated.id)
        await pins.pin(.issue, try #require(seed.byTitle["alpha"]?.id))
        await pins.refresh()
        #expect(pins.lastError == nil)
        #expect(pins.isPinned(.view, updated.id))
        #expect(pins.issues[seed.byTitle["alpha"]!.id]?.title == "alpha todo high mine overdue")
        await pins.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        await pins.refresh()
        #expect(pins.sortedPins.first?.itemType == .issue)
        await pins.unpin(.view, updated.id)
        await pins.refresh()
        #expect(!pins.isPinned(.view, updated.id))

        try await views.delete(updated)
        await views.refresh()
        #expect(views.view(id: updated.id) == nil)

        let search = SearchStore(
            api: seed.api, workspaceID: seed.byTitle["alpha"]!.workspaceID, defaults: UserDefaults(suiteName: "it-search")!)
        search.text = "foxtrot"
        await search.search()
        #expect(search.state.value?.issues.map(\.issue.id) == [seed.byTitle["foxtrot"]!.id])
    }
}
