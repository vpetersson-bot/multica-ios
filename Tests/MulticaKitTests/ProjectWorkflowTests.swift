import Foundation
import Testing

@testable import MulticaKit

private let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

private func projectJSON(workflowID: String? = nil, leadID: String = "u1") -> String {
    let workflow = workflowID.map { #""\#($0)""# } ?? "null"
    return #"""
        {"id":"p1","workspace_id":"ws-1","title":"Mobile launch","status":"in_progress","priority":"high",
         "lead_type":"member","lead_id":"\#(leadID)","workflow_id":\#(workflow),
         "created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-27T08:00:00Z"}
        """#
}

private let workflowsJSON = #"""
    {"workflows":[
     {"id":"wf2","name":"Design review","is_default":false,"owner_id":"u1","project_ids":["p9"],
      "steps":[{"status_key":"todo","handler":{"type":"member","id":"u1"}},{"status_key":"in_review","handler":{"type":"project_lead"}},
               {"status_key":"done","handler":{"type":"none"}},{"status_key":"cancelled","handler":{"type":"none"}}]},
     {"id":"wf1","name":"Default","is_default":true,"project_ids":[],
      "steps":[{"status_key":"backlog","handler":{"type":"none"}},{"status_key":"todo","handler":{"type":"none"}},
               {"status_key":"in_progress","handler":{"type":"none"}},{"status_key":"in_review","handler":{"type":"none"}},
               {"status_key":"done","handler":{"type":"none"}},{"status_key":"cancelled","handler":{"type":"none"}}]}],"total":2}
    """#

private let dryRunJSON = #"""
    {"dry_run":true,"plan":{"required":[{"status_key":"in_progress","issue_count":3,"suggested_status_key":"in_review"},
     {"status_key":"backlog","issue_count":2,"suggested_status_key":"triage"}],
     "unchanged":[{"status_key":"todo","issue_count":4}],"total_issues":9,"affected_issues":5}}
    """#

private func decodeProject(_ json: String) throws -> Project {
    try JSONDecoder.multica.decode(Project.self, from: Data(json.utf8))
}

private func workflows() throws -> [IssueWorkflow] {
    try JSONDecoder.multica.decode(IssueWorkflowList.self, from: Data(workflowsJSON.utf8)).workflows
}

@Suite("Project workflow models")
struct ProjectWorkflowModelTests {
    @Test func projectReadsItsWorkflowAndTreatsEmptyAsDefault() throws {
        #expect(try decodeProject(projectJSON(workflowID: "wf2")).workflowID == "wf2")
        #expect(try decodeProject(projectJSON()).workflowID == nil)
        #expect(try decodeProject(projectJSON(workflowID: "")).workflowID == nil)
    }

    @Test func createRequestSendsTheWorkflowOnlyWhenChosen() throws {
        let plain = try JSONDecoder().decode(
            [String: JSONValue].self, from: JSONEncoder().encode(CreateProjectRequest(title: "A")))
        #expect(plain["workflow_id"] == nil)
        let chosen = try JSONDecoder().decode(
            [String: JSONValue].self, from: JSONEncoder().encode(CreateProjectRequest(title: "A", workflowID: "wf2")))
        #expect(chosen["workflow_id"] == .string("wf2"))
    }

    @Test func switchRequestSendsNullForDefaultAndTheMappingOnlyWhenThereIsOne() throws {
        let toDefault = try JSONDecoder().decode(
            [String: JSONValue].self, from: JSONEncoder().encode(SetProjectWorkflowRequest(workflowID: nil, dryRun: true)))
        #expect(toDefault == ["workflow_id": .null, "dry_run": .bool(true)])
        let mapped = try JSONDecoder().decode(
            [String: JSONValue].self,
            from: JSONEncoder().encode(SetProjectWorkflowRequest(workflowID: "wf2", statusMapping: ["backlog": "todo"])))
        #expect(mapped["status_mapping"] == .object(["backlog": .string("todo")]))
        #expect(mapped["dry_run"] == .bool(false))
    }

    @Test func planSuggestsDestinationsTheTargetListsAndChecksCompleteness() throws {
        let plan = try JSONDecoder.multica.decode(ProjectWorkflowDryRun.self, from: Data(dryRunJSON.utf8)).plan
        #expect(plan.movingCount == 5)
        #expect(plan.stayingCount == 4)
        #expect(plan.totalIssues == 9)
        let target: [IssueStatus] = ["todo", "in_review", "done", "cancelled"]
        let mapping = plan.defaultMapping(targetKeys: target)
        // The suggestion when the target has it, else the first column.
        #expect(mapping == ["in_progress": "in_review", "backlog": "todo"])
        #expect(plan.isComplete(mapping, targetKeys: target))
        #expect(!plan.isComplete(["in_progress": "in_review"], targetKeys: target))
        #expect(!plan.isComplete(["in_progress": "blocked", "backlog": "todo"], targetKeys: target))
    }

    @Test func projectsResolveToTheirWorkflowOrDefault() throws {
        let all = try workflows()
        #expect(IssueWorkflow.resolve(for: try decodeProject(projectJSON(workflowID: "wf2")), in: all)?.id == "wf2")
        #expect(IssueWorkflow.resolve(for: try decodeProject(projectJSON()), in: all)?.id == "wf1")
        // A workflow that has since gone falls back to Default, as on the web.
        #expect(IssueWorkflow.resolve(for: try decodeProject(projectJSON(workflowID: "gone")), in: all)?.id == "wf1")
        #expect(all[0].handoffCount == 2)
        #expect(all[0].isUsed(by: try decodeProject(projectJSON(workflowID: "wf2"))))
        #expect(all[1].isUsed(by: try decodeProject(projectJSON())))
        #expect(!all[1].isUsed(by: try decodeProject(projectJSON(workflowID: "wf2"))))
    }

    @Test func adminsAndTheMemberLeadSwitchWorkflows() throws {
        let led = try decodeProject(projectJSON(leadID: "u1"))
        #expect(IssueWorkflow.canSwitch(for: led, userID: "u1", role: .member))
        #expect(!IssueWorkflow.canSwitch(for: led, userID: "u2", role: .member))
        #expect(IssueWorkflow.canSwitch(for: led, userID: "u2", role: .admin))
        #expect(IssueWorkflow.canSwitch(for: led, userID: "u2", role: .owner))
        var agentLed = led
        agentLed.leadType = .agent
        #expect(!IssueWorkflow.canSwitch(for: agentLed, userID: "u1", role: .member))
    }

    @Test func privateOverviewDecodesAndPutsTheLeadFirst() throws {
        let json = #"""
            {"projects":[{"id":"p2","title":"Payroll","icon":null,"lead_type":"member","lead_id":"u3","created_at":"2026-11-01T00:00:00Z",
              "archived_at":null,"is_member":false,"members":[{"user_id":"u2","name":"Sam","email":"s@x","avatar_url":null},
              {"user_id":"u3","name":"Lee","email":"l@x","avatar_url":null}]}],"total":1}
            """#
        let list = try JSONDecoder.multica.decode(PrivateProjectOverviewList.self, from: Data(json.utf8))
        let project = try #require(list.projects.first)
        #expect(!project.isMember)
        #expect(project.membersLeadFirst.map(\.userID) == ["u3", "u2"])
        #expect(project.isLead(project.members[1]))
    }
}

@MainActor
@Suite("Project workflow store")
struct ProjectWorkflowStoreTests {
    private func makeStore(_ transport: MockTransport, changed: @escaping @MainActor (Project) -> Void = { _ in })
        -> ProjectWorkflowStore
    {
        transport.respond("GET", "/api/issue-workflows", json: workflowsJSON)
        return ProjectWorkflowStore(api: APIClient(server: server, transport: transport), onProjectChanged: changed)
    }

    @Test func listsDefaultFirstAndResolvesTheCurrentWorkflow() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        #expect(store.workflows.map(\.id) == ["wf1", "wf2"])
        #expect(store.current(for: try decodeProject(projectJSON(workflowID: "wf2")))?.name == "Design review")
        let using = store.projects(using: store.workflows[0], among: [try decodeProject(projectJSON())])
        #expect(using.map(\.id) == ["p1"])
    }

    @Test func choosingDryRunsAndConfirmingSendsTheMapping() async throws {
        let transport = MockTransport()
        var changed: [Project] = []
        let store = makeStore(transport) { changed.append($0) }
        await store.refresh()
        let project = try decodeProject(projectJSON())

        // The workflow it already uses does nothing.
        await store.choose(store.workflows[0], for: project)
        #expect(store.pending == nil)
        #expect(transport.sentRequests.allSatisfy { $0.httpMethod == "GET" })

        transport.respond("POST", "/api/projects/p1/workflow", json: dryRunJSON)
        await store.choose(store.workflows[1], for: project)
        let dryRun = try #require(transport.sentRequests.last?.jsonBody)
        #expect(dryRun["dry_run"] == .bool(true))
        #expect(dryRun["workflow_id"] == .string("wf2"))
        let pending = try #require(store.pending)
        #expect(pending.mapping == ["in_progress": "in_review", "backlog": "todo"])

        store.setDestination("done", for: "backlog")
        transport.respond(
            "POST", "/api/projects/p1/workflow",
            json: #"{"project":\#(projectJSON(workflowID: "wf2")),"updated_issues":5,"plan":{}}"#)
        #expect(await store.confirm(current: project))
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "POST" }?.jsonBody)
        #expect(body["dry_run"] == .bool(false))
        #expect(body["status_mapping"] == .object(["in_progress": .string("in_review"), "backlog": .string("done")]))
        #expect(store.pending == nil)
        #expect(changed.map(\.workflowID) == ["wf2"])
        #expect(store.lastSwitch?.workflow == "Design review")
        #expect(store.lastSwitch?.moved == 5)
    }

    @Test func switchingBackToDefaultSendsNullAndARefusalKeepsTheSwitchPending() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        let project = try decodeProject(projectJSON(workflowID: "wf2"))
        transport.respond(
            "POST", "/api/projects/p1/workflow",
            json: #"{"dry_run":true,"plan":{"required":[],"unchanged":[{"status_key":"todo","issue_count":2}],"total_issues":2}}"#)
        await store.choose(store.workflows[0], for: project)
        #expect(transport.sentRequests.last?.jsonBody?["workflow_id"] == .null)
        #expect(store.pending?.isComplete == true)

        transport.respond(
            "POST", "/api/projects/p1/workflow", status: 403,
            json: #"{"error":"only workspace admins and the project lead can change this project's workflow"}"#)
        #expect(await store.confirm(current: project) == false)
        #expect(store.pending != nil)
        #expect(store.lastError == "only workspace admins and the project lead can change this project's workflow")
        // Nothing to map, so no mapping goes out.
        #expect(transport.sentRequests.last?.jsonBody?["status_mapping"] == nil)
    }

    @Test func aFailedDryRunShowsTheError() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("POST", "/api/projects/p1/workflow", status: 404, json: #"{"error":"project not found"}"#)
        await store.choose(store.workflows[1], for: try decodeProject(projectJSON()))
        #expect(store.pending == nil)
        #expect(store.lastError == "project not found")
    }

    @Test func workflowAndProjectEventsReReadTheList() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        let before = transport.sentRequests.count
        await store.apply(RealtimeEvent(type: "issue_workflow:changed"))
        await store.apply(RealtimeEvent(type: "project:updated"))
        await store.apply(RealtimeEvent(type: "issue:updated"))
        #expect(transport.sentRequests.count == before + 2)
    }
}

@MainActor
@Suite("Private projects store")
struct PrivateProjectsStoreTests {
    private let listJSON = #"""
        {"projects":[{"id":"p2","title":"Payroll","is_member":false,"members":[{"user_id":"u2","name":"Sam","email":"s@x"}]},
         {"id":"p3","title":"Hiring","is_member":true,"members":[{"user_id":"u1","name":"Dana","email":"d@x"}]}],"total":2}
        """#

    @Test func joiningPostsAndMarksTheOwnerAMember() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/projects/private", json: listJSON)
        let store = PrivateProjectsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(store.projects.map(\.isMember) == [false, true])

        transport.respond("POST", "/api/projects/p2/join", json: projectJSON().replacingOccurrences(of: #""p1""#, with: #""p2""#))
        transport.respond(
            "GET", "/api/projects/private", json: listJSON.replacingOccurrences(of: #""is_member":false"#, with: #""is_member":true"#))
        let joined = await store.join(store.projects[0])
        #expect(joined?.id == "p2")
        #expect(store.projects.allSatisfy { $0.isMember })
        #expect(transport.sentRequests.contains { $0.httpMethod == "POST" && $0.url?.path == "/api/projects/p2/join" })

        // Already a member: nothing to send.
        let count = transport.sentRequests.count
        #expect(await store.join(store.projects[1]) == nil)
        #expect(transport.sentRequests.count == count)
    }

    @Test func aRefusedJoinKeepsTheRowAndShowsWhy() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/projects/private", json: listJSON)
        let store = PrivateProjectsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        transport.respond(
            "POST", "/api/projects/p2/join", status: 403,
            json: #"{"error":"only workspace owners can list or join private projects they are not a member of"}"#)
        #expect(await store.join(store.projects[0]) == nil)
        #expect(store.projects[0].isMember == false)
        #expect(store.lastError == "only workspace owners can list or join private projects they are not a member of")
        #expect(store.joiningID == nil)
    }

    @Test func listFailureAndProjectEvents() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/projects/private", status: 403, json: #"{"error":"nope"}"#)
        let store = PrivateProjectsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(store.state.errorMessage == "nope")
        transport.respond("GET", "/api/projects/private", json: listJSON)
        await store.apply(RealtimeEvent(type: "project:members_changed"))
        #expect(store.projects.count == 2)
        let count = transport.sentRequests.count
        await store.apply(RealtimeEvent(type: "issue:updated"))
        #expect(transport.sentRequests.count == count)
    }
}

@MainActor
@Suite("Project pins")
struct ProjectPinTests {
    @Test func pinningAProjectRollsBackWhenRefusedAndUnpinsOptimistically() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/pins", json: "[]")
        let store = PinsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()

        transport.respond("POST", "/api/pins", status: 500, json: #"{"error":"boom"}"#)
        await store.pin(.project, "p1")
        #expect(!store.isPinned(.project, "p1"))
        #expect(store.lastError == "boom")

        transport.respond(
            "POST", "/api/pins",
            json: #"{"id":"pin1","item_type":"project","item_id":"p1","position":1,"created_at":"2026-11-28T08:00:00Z"}"#)
        await store.toggle(.project, "p1")
        #expect(store.isPinned(.project, "p1"))
        let body = transport.sentRequests.last?.jsonBody
        #expect(body == ["item_type": .string("project"), "item_id": .string("p1")])

        transport.respond("DELETE", "/api/pins/project/p1", status: 500, json: #"{"error":"later"}"#)
        await store.toggle(.project, "p1")
        #expect(store.isPinned(.project, "p1"))
        transport.respond("DELETE", "/api/pins/project/p1", status: 204, json: "")
        await store.unpin(.project, "p1")
        #expect(!store.isPinned(.project, "p1"))
    }
}
