import Foundation
import Testing

@testable import MulticaKit

@MainActor
@Suite("Stores")
struct StoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    @Test func inboxHidesArchivedSortsNewestFirstAndUsesServerUnreadCount() async throws {
        let transport = MockTransport()
        try transport.respond("GET", "/api/inbox", fixture: "inbox")
        transport.respond(
            "GET", "/api/inbox/unread-summary", json: #"[{"workspace_id":"ws-1","count":5},{"workspace_id":"ws-2","count":1}]"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1")

        await store.refresh()

        #expect(store.visibleItems.map(\.id) == ["inbox-1", "inbox-2"])
        #expect(store.unreadCount == 5)
        store.showUnreadOnly = true
        #expect(store.visibleItems.map(\.id) == ["inbox-1"])
    }

    @Test func inboxMarkReadRollsBackWhenServerRefuses() async throws {
        let transport = MockTransport()
        try transport.respond("GET", "/api/inbox", fixture: "inbox")
        transport.respond("GET", "/api/inbox/unread-summary", json: #"[{"workspace_id":"ws-1","count":1}]"#)
        transport.respond("POST", "/api/inbox/inbox-1/read", status: 500, json: #"{"message":"boom"}"#)
        let store = InboxStore(api: APIClient(server: server, transport: transport), workspaceID: "ws-1")
        await store.refresh()

        await store.markRead(store.visibleItems[0])

        #expect(store.visibleItems[0].read == false)
        #expect(store.unreadCount == 1)
    }

    @Test func groupingFollowsStatusOrderThenPriority() throws {
        let base = try Fixture.decode(MulticaKit.Issue.self, from: "issue")
        func issue(_ id: String, _ status: IssueStatus, _ priority: IssuePriority) -> MulticaKit.Issue {
            var copy = base
            copy.id = id
            copy.status = status
            copy.priority = priority
            return copy
        }
        let statuses = IssueStatus.builtInOrder.map(IssueStatusDefinition.builtIn)
        let sections = IssueGrouping.byStatus(
            [
                issue("a", .done, .low),
                issue("b", .todo, .low),
                issue("c", .todo, .urgent),
                issue("d", "qa", .none),
            ], statuses: statuses)

        #expect(sections.map(\.id) == ["todo", "done", "qa"])
        #expect(sections[0].issues.map(\.id) == ["c", "b"])
        #expect(sections[2].status.name == "Qa")
    }

    @Test func issueListPatchesUpdatesInPlaceAndRemovesDeleted() async throws {
        let transport = MockTransport()
        let issueJSON = String(decoding: try Fixture.data("issue"), as: UTF8.self)
        transport.respond("GET", "/api/issues", json: #"{"issues":[\#(issueJSON)],"total":1}"#)
        let store = IssueListStore(api: APIClient(server: server, transport: transport), query: IssueQuery())
        await store.refresh()

        var renamed = try Fixture.decode(MulticaKit.Issue.self, from: "issue")
        renamed.title = "Renamed"
        let payload = try JSONEncoder.multica.encode(["issue": renamed] as [String: MulticaKit.Issue])
        let update = RealtimeEvent(type: "issue:updated", payloadData: payload)
        await store.apply(update)
        #expect(store.state.value?.first?.title == "Renamed")
        #expect(transport.sentRequests.count == 1)

        await store.apply(RealtimeEvent(type: "issue:deleted", payload: .object(["issue_id": .string(renamed.id)])))
        #expect(store.state.value?.isEmpty == true)
    }

    @Test func myWorkMergesDirectAndAgentAssignments() async throws {
        let transport = MockTransport()
        let issueJSON = String(decoding: try Fixture.data("issue"), as: UTF8.self)
        transport.respond("GET", "/api/issues", json: #"{"issues":[\#(issueJSON)],"total":1}"#)
        let store = IssueListStore(api: APIClient(server: server, transport: transport), view: .myWork, userID: "u1")

        await store.refresh()

        #expect(store.state.value?.count == 1)
        let queries = transport.sentRequests.compactMap { $0.url?.query }.sorted()
        #expect(queries.count == 2)
        #expect(queries.contains { $0.contains("assignee_id=u1") })
        #expect(queries.contains { $0.contains("involves_user_id=u1") })
    }

    @Test func workingViewListsIssuesAgentsRunOnAndRefetchesOnTaskEvents() async throws {
        let transport = MockTransport()
        let issueJSON = String(decoding: try Fixture.data("issue"), as: UTF8.self)
        transport.respond(
            "GET", "/api/working-agents",
            json:
                #"[{"id":"a1","name":"Bot","running_task_count":2,"issue_ids":["i1","i2"]},{"id":"a2","name":"Other","issue_ids":["i2"]}]"#)
        transport.respond("GET", "/api/issues", json: #"{"issues":[\#(issueJSON)],"total":1}"#)
        let store = IssueListStore(api: APIClient(server: server, transport: transport), view: .working, userID: "u1")

        await store.refresh()

        #expect(store.state.value?.count == 1)
        let requests = transport.sentRequests
        #expect(requests.first?.url?.query == "type=issue")
        let items = URLComponents(url: try #require(requests.last?.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "ids" }?.value == "i1,i2")

        await store.apply(RealtimeEvent(type: "task:progress"))
        #expect(transport.sentRequests.count == 2)
        await store.apply(RealtimeEvent(type: "task:completed"))
        #expect(transport.sentRequests.count == 4)
    }

    @Test func subscribedViewWithNoSubscriptionsSkipsTheIssueFetch() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/issues/subscribed", json: #"{"issue_ids":[]}"#)
        let store = IssueListStore(api: APIClient(server: server, transport: transport), view: .subscribed, userID: "u1")

        await store.refresh()

        #expect(store.state.value?.isEmpty == true)
        #expect(transport.sentRequests.map { $0.url?.path } == ["/api/issues/subscribed"])
    }

    @Test func issueDetailBuildsThreadsAndPostsComments() async throws {
        let transport = MockTransport()
        try transport.respond("GET", "/api/issues/i1", fixture: "issue")
        try transport.respond("GET", "/api/issues/i1/timeline", fixture: "timeline")
        transport.respond(
            "POST", "/api/issues/i1/comments",
            json:
                #"{"id":"c-9","issue_id":"i1","author_type":"member","author_id":"u1","content":"Hi","type":"comment","parent_id":null,"reactions":[],"attachments":[],"created_at":"2026-11-28T00:00:00Z","updated_at":"2026-11-28T00:00:00Z","resolved_at":null}"#
        )
        let store = IssueDetailStore(api: APIClient(server: server, transport: transport), issueID: "i1")

        await store.refresh()
        #expect(store.rootEntries.map(\.id) == ["act-1", "c-1", "act-2"])
        #expect(store.replies(to: store.rootEntries[1]).map(\.id) == ["c-2"])

        let ok = await store.addComment("  Hi  ")
        #expect(ok)
        let post = try #require(transport.sentRequests.first { $0.httpMethod == "POST" })
        #expect(post.jsonBody?["content"] == .string("Hi"))
        #expect(post.jsonBody?["type"] == .string("comment"))
        #expect(await store.addComment("   ") == false)
    }

    @Test func signInStoresSessionAndAutoSelectsOnlyWorkspace() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/config", json: #"{"allow_signup":true,"daemon_setup_target":"self_host"}"#)
        transport.respond("POST", "/auth/send-code", status: 204, json: "")
        transport.respond("POST", "/auth/verify-code", json: #"{"token":"t1","user":{"id":"u1","name":"Alex","email":"alex@example.com"}}"#)
        transport.respond("GET", "/api/workspaces", json: #"[{"id":"ws-1","name":"Acme","slug":"acme","issue_prefix":"ACME"}]"#)
        let credentials = InMemoryCredentialStore()
        let model = AppModel(credentials: credentials, transport: transport, webSocketConnector: MockConnector())

        try await model.requestCode(email: " alex@example.com ", server: server)
        try await model.verify(email: "alex@example.com", code: "123456")

        guard case .ready(let session) = model.phase else {
            Issue.record("Expected ready, got \(model.phase)")
            return
        }
        #expect(session.workspace.slug == "acme")
        let stored = try #require(try credentials.load())
        #expect(stored.token == "t1")
        #expect(stored.workspaceSlug == "acme")
        #expect(stored.server == server)

        await model.signOut()
        #expect(try credentials.load() == nil)
        guard case .signedOut = model.phase else {
            Issue.record("Expected signed out")
            return
        }
    }

    @Test func restoreWithExpiredTokenSignsOut() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/me", status: 401, json: "{}")
        let credentials = InMemoryCredentialStore(StoredSession(server: server, token: "old", workspaceSlug: "acme"))
        let model = AppModel(credentials: credentials, transport: transport, webSocketConnector: MockConnector())

        await model.restore()

        guard case .signedOut = model.phase else {
            Issue.record("Expected signed out, got \(model.phase)")
            return
        }
        #expect(try credentials.load() == nil)
    }
}

@MainActor
@Suite("Autopilots")
struct AutopilotStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)
    let list = #"""
        {"autopilots":[
          {"id":"a1","title":"Weekly digest","assignee_type":"agent","assignee_id":"ag1","status":"paused","execution_mode":"create_issue","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
          {"id":"a2","title":"Nightly triage","assignee_type":"agent","assignee_id":"ag1","status":"active","execution_mode":"run_only","trigger_kinds":["schedule"],"next_run_at":"2026-11-29T02:00:00Z","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"},
          {"id":"a3","title":"Old","assignee_type":"agent","assignee_id":"ag1","status":"archived","execution_mode":"create_issue","created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
        ],"total":3}
        """#

    @Test func hidesArchivedAndSortsActiveFirst() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/autopilots", json: list)
        let store = AutopilotsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(store.visibleAutopilots.map(\.id) == ["a2", "a1"])
        #expect(store.visibleAutopilots[0].triggerKinds == ["schedule"])
        #expect(store.visibleAutopilots[0].nextRunAt != nil)
    }

    @Test func toggleRevertsWhenServerRefuses() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/autopilots", json: list)
        transport.respond("PATCH", "/api/autopilots/a1", status: 403, json: #"{"error":"not allowed"}"#)
        let store = AutopilotsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()

        await store.setEnabled(true, for: store.visibleAutopilots[1])

        #expect(store.visibleAutopilots.first { $0.id == "a1" }?.status == .paused)
        #expect(store.mutationError == "not allowed")
        let patch = try #require(transport.sentRequests.first { $0.httpMethod == "PATCH" })
        #expect(patch.jsonBody?["status"] == .string("active"))
    }
}

@MainActor
@Suite("Workspace directory agents")
struct DirectoryAgentsTests {
    @Test func agentsLoadedDistinguishesLoadingFromEmpty() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/agents", json: "[]")
        let directory = WorkspaceDirectory(
            api: APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!), transport: transport),
            workspaceID: "ws-1")
        #expect(!directory.agentsLoaded)
        await directory.refreshAgents()
        #expect(directory.agentsLoaded)
        #expect(directory.agents.isEmpty)
    }
}
