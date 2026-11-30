import Foundation
import Testing

@testable import MulticaKit

@MainActor
@Suite("Inbox snooze, archive and filters")
struct InboxTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)
    static let now = MulticaDateParser.parse("2026-11-28T12:00:00Z")!

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ string: String) -> Date { MulticaDateParser.parse(string)! }

    func item(
        _ id: String, issue: String? = nil, type: InboxItemType = .newComment, at: String = "2026-11-28T09:00:00Z",
        read: Bool = false, actor: String? = "u2", status: IssueStatus? = .todo, priority: IssuePriority? = .high,
        project: String? = nil, assignee: String? = nil, due: String? = nil, labels: [String] = [], snoozedUntil: String? = nil
    ) -> InboxItem {
        InboxItem(
            id: id, workspaceID: "ws-1", actorType: actor == nil ? nil : .member, actorID: actor, type: type, issueID: issue,
            title: id, issueStatus: issue == nil ? nil : status, issuePriority: issue == nil ? nil : priority, read: read,
            createdAt: date(at), snoozedUntil: snoozedUntil.map(date), issueProjectID: project,
            issueAssigneeType: assignee == nil ? nil : .agent, issueAssigneeID: assignee, issueDueDate: due, issueLabelIDs: labels)
    }

    // MARK: Decoding

    @Test func decodesSnoozeFieldsSnoozedListArchivePageAndFacets() throws {
        let row = try JSONDecoder.multica.decode(
            InboxItem.self,
            from: Data(
                #"{"id":"n1","type":"mentioned","title":"T","created_at":"2026-11-28T09:00:00Z","issue_id":"i1","snoozed_until":"2026-11-28T10:00:00Z","snoozed_at":"2026-11-28T08:00:00Z","issue_project_id":"p1","issue_assignee_type":"agent","issue_assignee_id":"ag1","issue_due_date":"2026-12-01","issue_label_ids":["l1"]}"#
                    .utf8))
        #expect(row.snoozedUntil == date("2026-11-28T10:00:00Z"))
        #expect(row.issueAssigneeType == .agent)
        #expect(row.issueLabelIDs == ["l1"])
        #expect(row.issueDueDate == "2026-12-01")

        let snoozed = try JSONDecoder.multica.decode(
            [SnoozedInboxIssue].self,
            from: Data(
                #"[{"issue_id":"i1","issue_identifier":"ACME-1","issue_title":"Ship","issue_status":"todo","item_id":"n1","snoozed_until":"2026-11-29T09:00:00Z","snoozed_at":"2026-11-28T09:00:00Z","updates":2}]"#
                    .utf8))
        #expect(snoozed.first?.id == "i1")
        #expect(snoozed.first?.updates == 2)

        let page = try JSONDecoder.multica.decode(
            ArchivedInboxPage.self,
            from: Data(
                #"{"items":[{"id":"n2","type":"new_comment","title":"A","created_at":"2026-11-27T09:00:00Z","archived":true}],"next_cursor":"abc","has_more":true}"#
                    .utf8))
        #expect(page.items.map(\.id) == ["n2"])
        #expect(page.nextCursor == "abc")

        let facets = try JSONDecoder.multica.decode(
            InboxFacetCounts.self, from: Data(#"{"statuses":{"todo":2},"types":{"mention":1},"unread_count":3}"#.utf8))
        #expect(facets.statuses["todo"] == 2)
        #expect(facets.unread == 3)
        #expect(facets.labels.isEmpty)
    }

    // MARK: Grouping and snooze

    @Test func showsOneRowPerIssueHidesSnoozedAndSortsReturnedIssuesByReturnTime() {
        let items = [
            item("a1", issue: "i1", at: "2026-11-28T09:00:00Z"),
            item("a2", issue: "i1", at: "2026-11-28T10:00:00Z"),
            item("b1", issue: "i2", at: "2026-11-28T11:00:00Z", snoozedUntil: "2026-11-28T13:00:00Z"),
            // Came back from a snooze at 11:30, so it sorts above a1/a2's 10:00.
            item("c1", issue: "i3", at: "2026-11-27T09:00:00Z", snoozedUntil: "2026-11-28T11:30:00Z"),
            item("d1", at: "2026-11-28T08:00:00Z"),
        ]
        let rows = InboxFiltering.visibleRows(items, filters: InboxFilters(), now: Self.now, calendar: Self.utc)
        #expect(rows.map(\.id) == ["c1", "a2", "d1"])
        #expect(rows[0].snoozeReturnedAt(now: Self.now) == date("2026-11-28T11:30:00Z"))
        #expect(rows[1].snoozeReturnedAt(now: Self.now) == nil)
    }

    @Test func snoozePresetsKeepTheClockByDayAndMoveNightSnoozesToMorning() {
        let day = InboxSnooze.options(now: Self.now, calendar: Self.utc)
        #expect(day.map(\.preset) == InboxSnooze.Preset.allCases)
        #expect(
            day.map(\.until) == [
                date("2026-11-28T13:00:00Z"), date("2026-11-28T15:00:00Z"), date("2026-11-29T12:00:00Z"),
                date("2026-12-01T12:00:00Z"), date("2026-12-05T12:00:00Z"),
            ])
        let night = InboxSnooze.options(now: date("2026-11-28T23:30:00Z"), calendar: Self.utc)
        #expect(night[0].until == date("2026-11-29T00:30:00Z"))
        #expect(night[2].until == date("2026-11-29T09:00:00Z"))
        #expect(InboxSnooze.defaultPickedTime(now: Self.now, calendar: Self.utc) == date("2026-11-29T09:00:00Z"))
        #expect(!InboxSnooze.isValid(Self.now, now: Self.now))
        #expect(!InboxSnooze.isValid(Self.now.addingTimeInterval(367 * 86_400), now: Self.now))
        #expect(InboxSnooze.isValid(Self.now.addingTimeInterval(60), now: Self.now))
        #expect(InboxSnooze.dayDistance(to: date("2026-11-29T01:00:00Z"), now: Self.now, calendar: Self.utc) == 1)
    }

    // MARK: Filters

    @Test func notificationDimensionsMatchAnyRowOfTheIssueAndShowThatRow() {
        let items = [
            item("m", issue: "i1", type: .mentioned, at: "2026-11-27T09:00:00Z", read: true),
            item("c", issue: "i1", type: .newComment, at: "2026-11-28T09:00:00Z"),
            item("s", issue: "i2", type: .statusChanged, at: "2026-11-28T08:00:00Z"),
        ]
        var filters = InboxFilters()
        filters.types = [.mention]
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id) == ["m"])
        filters.negated = [.type]
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id) == ["c", "s"])
        filters = InboxFilters()
        filters.unreadOnly = true
        filters.types = [.mention]
        // Rendered row is the read mention, so "only unread" drops it.
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).isEmpty)
    }

    @Test func issueDimensionsSkipIssuelessRowsEvenWhenNegated() {
        let items = [
            item("a", issue: "i1", status: .todo, project: "p1", assignee: "ag1", labels: ["l1"]),
            item("b", issue: "i2", status: .done, project: nil, assignee: nil),
            item("c"),
        ]
        var filters = InboxFilters()
        filters.statuses = [.done]
        filters.negated = [.status]
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id) == ["a"])
        filters = InboxFilters()
        filters.projects = [InboxFilters.noneValue]
        filters.assignees = [InboxFilters.noneValue]
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id) == ["b"])
        filters = InboxFilters()
        filters.labels = ["l1"]
        filters.assignees = ["agent:ag1"]
        filters.actors = ["member:u2"]
        #expect(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id) == ["a"])
        filters = InboxFilters()
        filters.agent = .running
        #expect(
            InboxFiltering.visibleRows(items, filters: filters, activeIssueIDs: ["i2"], now: Self.now, calendar: Self.utc).map(\.id)
                == ["b"])
        filters.agent = .idle
        #expect(
            InboxFiltering.visibleRows(items, filters: filters, activeIssueIDs: ["i2"], now: Self.now, calendar: Self.utc).map(\.id)
                == ["a"])
    }

    @Test func dueDateAndReceivedBucketsFollowTheViewersDay() {
        // 2026-11-28 is a Saturday: this week is Mon 23rd to Sun 29th.
        let items = [
            item("over", issue: "i1", due: "2026-11-27"),
            item("today", issue: "i2", due: "2026-11-28"),
            item("sun", issue: "i3", due: "2026-11-29"),
            item("later", issue: "i4", due: "2026-12-04"),
            item("none", issue: "i5", at: "2026-11-20T09:00:00Z"),
        ]
        func ids(_ buckets: [DueDateBucket]) -> Set<String> {
            var filters = InboxFilters()
            filters.dueDates = buckets
            return Set(InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id))
        }
        #expect(ids([.overdue]) == ["over"])
        #expect(ids([.today]) == ["today"])
        #expect(ids([.thisWeek]) == ["over", "today", "sun"])
        #expect(ids([.next7Days]) == ["today", "sun", "later"])
        #expect(ids([.none]) == ["none"])

        var filters = InboxFilters()
        filters.received = .last7Days
        #expect(!InboxFiltering.visibleRows(items, filters: filters, now: Self.now, calendar: Self.utc).map(\.id).contains("none"))
    }

    @Test func facetCountsIgnoreTheirOwnDimension() {
        let items = [
            item("a", issue: "i1", type: .mentioned, status: .todo),
            item("b", issue: "i2", type: .newComment, read: true, status: .done),
            item("c", issue: "i3", type: .newComment, status: .todo),
        ]
        var filters = InboxFilters()
        filters.statuses = [.todo]
        let counts = InboxFiltering.facetCounts(items, filters: filters, now: Self.now, calendar: Self.utc)
        #expect(counts.statuses == ["todo": 2, "done": 1])
        #expect(counts.types == ["mention": 1, "comment": 1])
        #expect(counts.unread == 2)
    }

    @Test func archivedQueryIsSortedAndCarriesTheViewersDay() {
        var filters = InboxFilters()
        filters.types = [.run, .mention]
        filters.dueDates = [.today]
        filters.negated = [.type, .label]
        filters.received = .today
        filters.unreadOnly = true
        filters.agent = .running
        let query = filters.forArchive.archivedQuery(now: Self.now, calendar: Self.utc)
        let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        #expect(values["types"] == "mention,run")
        // "is not" without values is dropped.
        #expect(values["negated"] == "type")
        #expect(values["due_dates"] == "today")
        #expect(values["today"] == "2026-11-28")
        #expect(values["received_after"] == "2026-11-28T00:00:00Z")
        #expect(values["unread_only"] == "true")
        #expect(filters.activeCount == 5)
    }

    // MARK: InboxStore

    func inboxTransport() -> MockTransport {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/inbox",
            json: #"""
                [{"id":"n1","workspace_id":"ws-1","type":"new_comment","issue_id":"i1","title":"One","read":false,"created_at":"2026-11-28T09:00:00Z","issue_label_ids":[]},
                 {"id":"n0","workspace_id":"ws-1","type":"mentioned","issue_id":"i1","title":"One","read":false,"created_at":"2026-11-28T08:00:00Z","issue_label_ids":[]},
                 {"id":"n2","workspace_id":"ws-1","type":"status_changed","issue_id":"i2","title":"Two","read":true,"created_at":"2026-11-28T07:00:00Z","issue_label_ids":[]}]
                """#)
        transport.respond("GET", "/api/inbox/unread-summary", json: #"[{"workspace_id":"ws-1","count":1}]"#)
        transport.respond(
            "GET", "/api/inbox/snoozed",
            json:
                #"[{"issue_id":"i9","item_id":"n9","issue_title":"Later","snoozed_until":"2026-11-30T09:00:00Z","snoozed_at":"2026-11-27T09:00:00Z","updates":0}]"#
        )
        return transport
    }

    @Test func snoozeHidesTheIssueAtOnceAndSendsTheTime() async throws {
        let transport = inboxTransport()
        transport.respond("POST", "/api/inbox/n1/snooze", json: #"{"issue_id":"i1","snoozed_until":"2026-11-28T15:00:00Z","count":2}"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1") { Self.now }
        await store.refresh()
        #expect(store.visibleItems.map(\.id) == ["n1", "n2"])
        #expect(store.snoozed.map(\.issueID) == ["i9"])

        let until = date("2026-11-28T15:00:00Z")
        try await store.snooze(store.visibleItems[0], until: until)

        #expect(store.visibleItems.map(\.id) == ["n2"])
        #expect(store.snoozed.map(\.issueID) == ["i1", "i9"])
        #expect(store.nextWake == until)
        let request = try #require(transport.sentRequests.last { $0.url?.path == "/api/inbox/n1/snooze" })
        #expect(request.jsonBody?["until"]?.stringValue == "2026-11-28T15:00:00Z")
    }

    @Test func snoozeRollsBackWhenTheServerRefuses() async throws {
        let transport = inboxTransport()
        transport.respond("POST", "/api/inbox/n1/snooze", status: 400, json: #"{"error":"until must be in the future"}"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1") { Self.now }
        await store.refresh()

        await #expect(throws: (any Error).self) {
            try await store.snooze(store.visibleItems[0], until: date("2026-11-28T15:00:00Z"))
        }

        #expect(store.visibleItems.map(\.id) == ["n1", "n2"])
        #expect(store.snoozed.map(\.issueID) == ["i9"])
    }

    @Test func unsnoozeRemovesTheEntryAndRestoresReadOnRequest() async throws {
        let transport = inboxTransport()
        transport.respond("POST", "/api/inbox/n9/unsnooze", json: #"{"issue_id":"i9","count":1}"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1") { Self.now }
        await store.refresh()
        transport.respond("GET", "/api/inbox/snoozed", json: "[]")

        try await store.unsnooze(store.snoozed[0], read: true)

        #expect(store.snoozed.isEmpty)
        let request = try #require(transport.sentRequests.last { $0.url?.path == "/api/inbox/n9/unsnooze" })
        #expect(request.jsonBody?["read"] == .bool(true))
    }

    @Test func markReadAndArchiveApplyToTheWholeIssue() async throws {
        let transport = inboxTransport()
        transport.respond(
            "POST", "/api/inbox/n1/read",
            json: #"{"id":"n1","type":"new_comment","title":"One","read":true,"created_at":"2026-11-28T09:00:00Z"}"#)
        transport.respond(
            "POST", "/api/inbox/n1/archive",
            json: #"{"id":"n1","type":"new_comment","title":"One","archived":true,"created_at":"2026-11-28T09:00:00Z"}"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1") { Self.now }
        await store.refresh()

        await store.markRead(store.visibleItems[0])
        #expect(store.state.value?.filter { $0.issueID == "i1" }.allSatisfy(\.read) == true)

        try await store.archive(store.visibleItems[0])
        // The older notification on the same issue doesn't take its place.
        #expect(store.visibleItems.map(\.id) == ["n2"])
    }

    @Test func snoozeEventsFromAnotherClientRefetch() async throws {
        let transport = inboxTransport()
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1") { Self.now }
        await store.refresh()
        transport.respond("GET", "/api/inbox/snoozed", json: "[]")

        await store.apply(RealtimeEvent(type: "inbox:unsnoozed", payload: ["issue_id": "i9"]))

        #expect(store.snoozed.isEmpty)
    }

    // MARK: ArchivedInboxStore

    @Test func archivedViewLoadsFilteredPagesAndFacets() async throws {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/inbox/archived/page",
            json:
                #"{"items":[{"id":"a1","type":"mentioned","issue_id":"i1","title":"A","archived":true,"created_at":"2026-11-27T09:00:00Z"}],"next_cursor":"c1","has_more":true}"#
        )
        transport.respond("GET", "/api/inbox/archived/facets", json: #"{"types":{"mention":1},"unread_count":0}"#)
        let store = ArchivedInboxStore(api: APIClient(server: server, transport: transport)) { Self.now }
        store.filters.types = [.mention]
        store.filters.agent = .idle

        await store.refresh()

        #expect(store.items.map(\.id) == ["a1"])
        #expect(store.hasMore)
        #expect(store.facets.types == ["mention": 1])
        let first = try #require(transport.sentRequests.first { $0.url?.path == "/api/inbox/archived/page" })
        let query = URLComponents(url: first.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "types", value: "mention")))
        #expect(query.contains(URLQueryItem(name: "limit", value: "50")))
        #expect(!query.contains { $0.name == "agent" })

        transport.respond(
            "GET", "/api/inbox/archived/page",
            json:
                #"{"items":[{"id":"a1","type":"mentioned","issue_id":"i1","title":"A","archived":true,"created_at":"2026-11-27T09:00:00Z"},{"id":"a2","type":"mentioned","issue_id":"i2","title":"B","archived":true,"created_at":"2026-11-26T09:00:00Z"}],"next_cursor":null,"has_more":false}"#
        )
        await store.loadMore()

        #expect(store.items.map(\.id) == ["a1", "a2"])
        #expect(!store.hasMore)
        let next = try #require(transport.sentRequests.last { $0.url?.path == "/api/inbox/archived/page" })
        #expect(next.url?.query?.contains("cursor=c1") == true)
    }

    @Test func unarchiveRemovesTheRowAndRestoresItOnFailure() async throws {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/inbox/archived/page",
            json:
                #"{"items":[{"id":"a1","type":"mentioned","issue_id":"i1","title":"A","archived":true,"created_at":"2026-11-27T09:00:00Z"},{"id":"a2","type":"new_comment","issue_id":"i2","title":"B","archived":true,"created_at":"2026-11-26T09:00:00Z"}],"has_more":false}"#
        )
        transport.respond("GET", "/api/inbox/archived/facets", json: "{}")
        transport.respond(
            "POST", "/api/inbox/a1/unarchive",
            json: #"{"id":"a1","type":"mentioned","title":"A","created_at":"2026-11-27T09:00:00Z","count":1}"#)
        transport.respond("POST", "/api/inbox/a2/unarchive", status: 500, json: #"{"error":"boom"}"#)
        let store = ArchivedInboxStore(api: APIClient(server: server, transport: transport)) { Self.now }
        await store.refresh()

        try await store.unarchive(store.items[0])
        #expect(store.items.map(\.id) == ["a2"])

        await #expect(throws: (any Error).self) { try await store.unarchive(store.items[0]) }
        #expect(store.items.map(\.id) == ["a2"])
    }
}
