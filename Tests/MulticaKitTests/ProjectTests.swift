import Foundation
import Testing

@testable import MulticaKit

private let projectJSON = #"""
    {"id":"p1","workspace_id":"ws-1","title":"Mobile launch","visibility":"private","description":"Ship it","icon":"📱",
     "status":"in_progress","priority":"high","lead_type":"member","lead_id":"u1","creator_type":"member","creator_id":"u2",
     "start_date":"2026-11-01","due_date":"2026-12-20","issue_count":12,"done_count":5,"resource_count":2,
     "progress":{"unit":"issues","scope":11,"completed":4,"started":3,"unstarted":4,"cancelled":1,"percent":36},
     "archived_at":null,"archived_by_type":null,"archived_by_id":null,"workflow_id":null,
     "created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-27T08:00:00Z","last_activity_at":"2026-11-28T08:00:00.123Z"}
    """#

private func project(_ id: String = "p", _ title: String = "P", mutate: (inout Project) -> Void = { _ in }) -> Project {
    var project = Project(id: id, workspaceID: "ws-1", title: title, createdAt: .distantPast, updatedAt: .distantPast)
    mutate(&project)
    return project
}

@Suite("Project models")
struct ProjectModelTests {
    @Test func projectDecodesAccessCreatorAndProgress() throws {
        let project = try JSONDecoder.multica.decode(Project.self, from: Data(projectJSON.utf8))
        #expect(project.visibility == .private)
        #expect(project.creatorType == .member)
        #expect(project.creatorID == "u2")
        #expect(project.resourceCount == 2)
        #expect(project.lastActivityAt != nil)
        #expect(project.progress == ProjectProgress(scope: 11, completed: 4, started: 3, unstarted: 4, cancelled: 1, percent: 36))
        #expect(project.completion == 0.36)
    }

    @Test func olderProjectPayloadsKeepDefaults() throws {
        let json =
            #"{"id":"p","title":"Old","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z","progress":{"scope":4,"completed":1,"started":1,"percent":25}}"#
        let project = try JSONDecoder.multica.decode(Project.self, from: Data(json.utf8))
        #expect(project.visibility == .workspace)
        #expect(project.creatorType == nil)
        #expect(project.progress?.unstarted == 2)
        #expect(project.progress?.cancelled == 0)
    }

    @Test func progressDetailDecodesBreakdownsHistoryAndForecast() throws {
        let json = #"""
            {"progress":{"unit":"issues","scope":10,"completed":4,"started":2,"unstarted":4,"cancelled":0,"percent":40},
             "by_assignee":[{"assignee_type":"agent","assignee_id":"ag1","scope":6,"completed":3,"started":1},
                            {"assignee_type":null,"assignee_id":null,"scope":4,"completed":1,"started":1}],
             "by_label":[{"label_id":"l1","scope":5,"completed":2,"started":0},{"label_id":null,"scope":5,"completed":2,"started":2}],
             "history":[{"date":"2026-11-14","scope":6,"started":1,"completed":1},{"date":"2026-11-28","scope":10,"started":2,"completed":4}],
             "forecast":{"completion_date":"2026-12-26","weekly_velocity":1.5}}
            """#
        let detail = try JSONDecoder.multica.decode(ProjectProgressDetail.self, from: Data(json.utf8))
        #expect(detail.byAssignee[0].actor == ActorRef(type: .agent, id: "ag1"))
        #expect(detail.byAssignee[1].actor == nil)
        #expect(detail.byLabel[1].labelID == nil)
        #expect(detail.history.count == 2)
        #expect(detail.forecast == ProjectProgressForecast(completionDate: "2026-12-26", weeklyVelocity: 1.5))

        let empty = try JSONDecoder.multica.decode(ProjectProgressDetail.self, from: Data(#"{"forecast":null}"#.utf8))
        #expect(empty.progress.scope == 0)
        #expect(empty.history.isEmpty)
    }

    @Test func activityPageDecodesEntriesAndCursor() throws {
        let json = #"""
            {"entries":[{"id":"a1","issue_id":"i1","issue_identifier":"ACME-1","issue_title":"Sign-in","issue_status":"done",
              "actor_type":"agent","actor_id":"ag1","action":"status_changed","details":{"from":"in_review","to":"done"},
              "created_at":"2026-11-28T08:00:00Z"}],"next_cursor":"abc"}
            """#
        let page = try JSONDecoder.multica.decode(ProjectActivityPage.self, from: Data(json.utf8))
        #expect(page.nextCursor == "abc")
        #expect(page.entries[0].issueStatus == .done)
        #expect(page.entries[0].details["to"] == .string("done"))
    }

    @Test func resourcesDecodeBothShapesAndKeepUnknownTypes() throws {
        let json = #"""
            {"resources":[
             {"id":"r1","project_id":"p1","workspace_id":"ws-1","resource_type":"github_repo","resource_ref":{"url":"https://github.com/acme/app.git","ref":"main"},"label":null,"position":0,"created_at":"2026-11-01T00:00:00Z","created_by":null},
             {"id":"r2","project_id":"p1","workspace_id":"ws-1","resource_type":"local_directory","resource_ref":{"local_path":"/Users/dana/src/app","daemon_id":"d1","label":"App","execution_mode":"worktree"},"label":null,"position":1,"created_at":"2026-11-01T00:00:00Z","created_by":"u1"},
             {"id":"r3","project_id":"p1","workspace_id":"ws-1","resource_type":"notion_page","resource_ref":{"page":"x"},"label":"Spec","position":2,"created_at":"2026-11-01T00:00:00Z","created_by":null}],"total":3}
            """#
        let resources = try JSONDecoder.multica.decode(ProjectResourceList.self, from: Data(json.utf8)).resources
        #expect(resources[0].displayName == "acme/app")
        #expect(resources[0].resourceRef.ref == "main")
        #expect(resources[1].displayName == "App")
        #expect(resources[1].resourceRef.executionMode == .worktree)
        #expect(resources[2].resourceType.rawValue == "notion_page")
        #expect(resources[2].displayName == "Spec")
    }

    @Test func repoNamesFromEveryURLShape() {
        #expect(ProjectResource.repoName("https://github.com/acme/app") == "acme/app")
        #expect(ProjectResource.repoName("git@github.com:acme/app.git") == "acme/app")
        #expect(ProjectResource.repoName("github-work:team/repo.git") == "team/repo")
        #expect(ProjectResource.repoName("ssh://git@host:22/acme/app.git/") == "acme/app")
    }

    @Test func repositoryInputMatchesTheWebChecks() {
        #expect(RepositoryInput.looksLikeURL("https://github.com/acme/app"))
        #expect(RepositoryInput.looksLikeURL("git@github.com:acme/app.git"))
        #expect(RepositoryInput.looksLikeURL("github-work:team/repo"))
        #expect(!RepositoryInput.looksLikeURL("acme app"))
        #expect(!RepositoryInput.looksLikeURL("acme/app"))
        #expect(!RepositoryInput.looksLikeURL("user@:path"))
        #expect(!RepositoryInput.looksLikeURL("host:"))
        #expect(RepositoryInput.isRejectedBranch(String(repeating: "a1", count: 20)))
        #expect(!RepositoryInput.isRejectedBranch("main"))
        #expect(!RepositoryInput.isRejectedBranch("deadbeef"))
    }

    @Test func createRequestOmitsEmptyFieldsAndSendsMembersOnlyWhenPrivate() throws {
        var request = CreateProjectRequest(title: "New", description: "", icon: "🚀", lead: ActorRef(type: .agent, id: "ag1"))
        var body = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder.multica.encode(request))
        #expect(body["description"] == nil)
        #expect(body["visibility"] == nil)
        #expect(body["member_ids"] == nil)
        #expect(body["resources"] == nil)
        #expect(body["lead_type"] == .string("agent"))
        #expect(body["status"] == .string("planned"))

        request.visibility = .private
        request.memberIDs = ["u2"]
        request.resources = [
            CreateProjectResourceRequest(resourceType: .githubRepo, resourceRef: .githubRepo(url: " https://github.com/a/b ", branch: " "))
        ]
        body = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder.multica.encode(request))
        #expect(body["visibility"] == .string("private"))
        #expect(body["member_ids"] == .array([.string("u2")]))
        #expect(
            body["resources"]
                == .array([
                    .object(["resource_type": .string("github_repo"), "resource_ref": .object(["url": .string("https://github.com/a/b")])])
                ]))
    }

    @Test func updateRequestSendsNullOnlyForClearedFields() throws {
        var request = UpdateProjectRequest(title: "Renamed")
        #expect(!request.isEmpty)
        request.lead = .clear
        request.dueDate = .set("2026-12-31")
        request.startDate = .clear
        let json = String(decoding: try JSONEncoder.multica.encode(request), as: UTF8.self)
        #expect(json == #"{"due_date":"2026-12-31","lead_id":null,"lead_type":null,"start_date":null,"title":"Renamed"}"#)
        #expect(UpdateProjectRequest().isEmpty)
    }

    @Test func runtimeMachinesGroupByDaemonAndTitleLikeTheWeb() {
        let machines = RuntimeMachine.machines(from: [
            RuntimeSummary(id: "r1", daemonID: "daemon-aaaaaaaaaaaa", name: "Claude", status: "offline"),
            RuntimeSummary(id: "r2", daemonID: "d2", name: "Claude (studio.local)"),
            RuntimeSummary(id: "r3", daemonID: "d2", name: "Codex (studio.local)"),
            RuntimeSummary(id: "r4", daemonID: "d3", name: "Claude", customName: "Build box"),
            RuntimeSummary(id: "r5", daemonID: nil, name: "Cloud", runtimeMode: "cloud"),
            RuntimeSummary(id: "r6", daemonID: "d4", name: "Claude", deviceInfo: "mini · macOS 15"),
        ])
        #expect(machines.map(\.title) == ["Build box", "mini", "studio.local", "daemon-a..."])
        #expect(machines.last?.isOnline == false)
    }
}

@Suite("Project insights")
struct ProjectInsightsTests {
    @Test func progressFallsBackToIssueCountsOnOlderServers() {
        let summary = project {
            $0.issueCount = 8; $0.doneCount = 3
        }.progressSummary
        #expect(summary == ProjectProgress(scope: 8, completed: 3, started: 0, unstarted: 5, cancelled: 0, percent: 37))
        #expect(project().progressSummary.percent == 0)
        #expect(
            project {
                $0.issueCount = 2; $0.doneCount = 5
            }.progressSummary.completed == 2)
    }

    @Test func calendarDaysAreUTC() throws {
        #expect(ProjectDay.daysBetween("2026-11-01", "2026-11-29") == 28)
        #expect(ProjectDay.daysBetween("2026-03-28", "2026-03-30") == 2)
        #expect(ProjectDay.daysBetween("2026-12-01", "2026-11-30") == -1)
        #expect(ProjectDay.daysBetween("bad", "2026-11-30") == nil)
        let date = try #require(ProjectDay.date("2026-11-28"))
        #expect(ProjectDay.calendar.component(.day, from: date) == 28)
        #expect(ProjectDay.format("2026-11-28", locale: Locale(identifier: "en_US")) == "Nov 28")
    }

    @Test func trendSpansToTheLaterOfDueDateAndForecast() throws {
        let history = [
            ProjectProgressPoint(date: "2026-11-14", scope: 6, started: 1, completed: 1),
            ProjectProgressPoint(date: "2026-11-21", scope: 9, started: 2, completed: 2),
            ProjectProgressPoint(date: "2026-11-28", scope: 8, started: 2, completed: 4),
        ]
        #expect(ProjectTrend(history: Array(history.prefix(1)), forecast: nil, dueDate: nil) == nil)

        let plain = try #require(ProjectTrend(history: history, forecast: nil, dueDate: nil))
        #expect(plain.end == "2026-11-28")
        #expect(plain.span == 14)
        #expect(plain.maxScope == 9)

        let forecast = ProjectProgressForecast(completionDate: "2026-12-26", weeklyVelocity: 1)
        let ahead = try #require(ProjectTrend(history: history, forecast: forecast, dueDate: "2026-12-10"))
        #expect(ahead.due == "2026-12-10")
        #expect(ahead.end == "2026-12-26")

        let late = try #require(ProjectTrend(history: history, forecast: forecast, dueDate: "2027-01-05"))
        #expect(late.end == "2027-01-05")

        // A due date before the history starts is left off the chart.
        let past = try #require(ProjectTrend(history: history, forecast: nil, dueDate: "2026-11-01"))
        #expect(past.due == nil)
        #expect(past.end == "2026-11-28")
    }

    @Test func forecastNoteComparesTheForecastWithTheDueDate() {
        let progress = ProjectProgress(scope: 10, completed: 4)
        let history = [
            ProjectProgressPoint(date: "2026-11-21", scope: 10, started: 0, completed: 2),
            ProjectProgressPoint(date: "2026-11-28", scope: 10, started: 0, completed: 4),
        ]
        let forecast = ProjectProgressForecast(completionDate: "2026-12-20", weeklyVelocity: 2)
        func note(_ due: String?, _ forecast: ProjectProgressForecast? = forecast) -> ProjectForecastNote? {
            ProjectForecastNote(progress: progress, history: history, forecast: forecast, dueDate: due)
        }
        #expect(note(nil) == .noDueDate(date: "2026-12-20"))
        #expect(note("2026-12-25") == .aheadOfDueDate(date: "2026-12-20", days: 5))
        #expect(note("2026-12-18") == .behindDueDate(date: "2026-12-20", days: 2))
        #expect(note("2026-12-18")?.slipsPastDueDate == true)
        #expect(note("2026-12-20") == .onDueDate(date: "2026-12-20"))
        #expect(note("2026-12-25", nil) == .tooFewCompletions)
        #expect(ProjectForecastNote(progress: progress, history: [], forecast: nil, dueDate: nil) == nil)
        #expect(
            ProjectForecastNote(progress: ProjectProgress(scope: 3, completed: 3), history: history, forecast: forecast, dueDate: nil)
                == nil)
    }

    @Test func breakdownRowsKeepServerOrderAndFilterIssues() {
        let detail = ProjectProgressDetail(
            progress: ProjectProgress(scope: 10, completed: 4),
            byAssignee: [
                ProjectProgressAssignee(assigneeType: .agent, assigneeID: "ag1", scope: 6, completed: 3),
                ProjectProgressAssignee(assigneeType: nil, assigneeID: nil, scope: 4, completed: 1),
            ],
            byLabel: [
                ProjectProgressLabel(labelID: "l1", scope: 5, completed: 2), ProjectProgressLabel(labelID: nil, scope: 0, completed: 0),
            ])
        let assignees = ProjectBreakdownRow.byAssignee(detail)
        #expect(assignees.map(\.subject) == [.assignee(ActorRef(type: .agent, id: "ag1")), .unassigned])
        #expect(assignees[0].fraction == 0.5)
        #expect(assignees[0].issueQuery?.assigneeIDs == ["ag1"])
        #expect(assignees[1].issueQuery == nil)
        let labels = ProjectBreakdownRow.byLabel(detail)
        #expect(labels[0].issueQuery?.labelIDs == ["l1"])
        #expect(labels[1].subject == .unlabeled)
        #expect(labels[1].fraction == 0)
    }

    @Test func permissionsMirrorTheServerRules() {
        let open = project {
            $0.creatorType = .member; $0.creatorID = "u2"
        }
        #expect(
            ProjectPermissions(project: open, userID: "u1", role: .guest) == ProjectPermissions(project: open, userID: "u9", role: .guest))
        let guest = ProjectPermissions(project: open, userID: "u1", role: .guest)
        #expect(!guest.canEdit && !guest.canDelete && !guest.canManageAccess && !guest.canChangeLead)

        let member = ProjectPermissions(project: open, userID: "u1", role: .member)
        #expect(member.canEdit && !member.canDelete && !member.canManageAccess && member.canChangeLead)
        #expect(ProjectPermissions(project: open, userID: "u2", role: .member).canDelete)
        #expect(ProjectPermissions(project: open, userID: "u1", role: .admin).canDelete)
        #expect(ProjectPermissions(project: open, userID: "u1", role: .owner).canManageAccess)

        let secret = project {
            $0.visibility = .private; $0.leadType = .member; $0.leadID = "u1"
        }
        #expect(ProjectPermissions(project: secret, userID: "u1", role: .member).canManageAccess)
        #expect(!ProjectPermissions(project: secret, userID: "u2", role: .member).canChangeLead)
        #expect(ProjectPermissions(project: secret, userID: "u2", role: .member, managerID: "u2").canManageAccess)
        #expect(!ProjectPermissions(project: secret, userID: "u1", role: .member, managerID: "u2").canManageAccess)
    }

    @Test func archiveAsksOnlyWhenWorkIsOpenOrAutopilotsWouldPause() {
        let done = project("p1") {
            $0.issueCount = 3; $0.doneCount = 3
        }
        let autopilot = Autopilot(
            id: "a", title: "Nightly", projectID: "p1", assigneeID: "ag1", status: .active, createdAt: .distantPast, updatedAt: .distantPast
        )
        #expect(!ProjectArchivePlan(project: done, autopilots: []).needsConfirmation)
        #expect(ProjectArchivePlan(project: done, autopilots: [autopilot]).activeAutopilots == 1)
        var paused = autopilot
        paused.status = .paused
        #expect(!ProjectArchivePlan(project: done, autopilots: [paused]).needsConfirmation)
        let open = project("p1") {
            $0.issueCount = 5; $0.doneCount = 3
        }
        #expect(ProjectArchivePlan(project: open, autopilots: []).openIssues == 2)
    }
}

@Suite("Project listing")
struct ProjectListingTests {
    let projects = [
        project("a", "Alpha") {
            $0.status = .inProgress; $0.priority = .low; $0.dueDate = "2026-12-01"; $0.issueCount = 4; $0.doneCount = 1
        },
        project("b", "beta") {
            $0.status = .completed; $0.priority = .urgent; $0.issueCount = 2; $0.doneCount = 2
        },
        project("c", "Gamma") {
            $0.status = .planned; $0.dueDate = "2026-11-30"; $0.archivedAt = .now
        },
        project("d", "Delta") {
            $0.status = .cancelled; $0.priority = .high; $0.dueDate = "2027-01-01"
        },
    ]

    @Test func scopesSplitTheLifecycleAndKeepArchivedApart() {
        #expect(projects.filter(ProjectScope.all.contains).map(\.id) == ["a", "b", "d"])
        #expect(projects.filter(ProjectScope.active.contains).map(\.id) == ["a"])
        #expect(projects.filter(ProjectScope.closed.contains).map(\.id) == ["b", "d"])
        #expect(projects.filter(ProjectScope.archived.contains).map(\.id) == ["c"])
        #expect(ProjectScope.counts(projects) == [.all: 3, .active: 1, .closed: 2, .archived: 1])
    }

    @Test func sortsUseTheWebDirectionsAndTieBreakers() {
        #expect(ProjectSort(field: .name).sorted(projects).map(\.id) == ["a", "b", "d", "c"])
        #expect(ProjectSort(field: .priority).sorted(projects).map(\.id) == ["b", "d", "a", "c"])
        #expect(ProjectSort(field: .status).sorted(projects).map(\.id) == ["c", "a", "b", "d"])
        #expect(ProjectSort(field: .progress).sorted(projects).map(\.id) == ["b", "a", "d", "c"])
        // Projects without a due date go last in both directions.
        #expect(ProjectSort(field: .dueDate).sorted(projects).map(\.id) == ["c", "a", "d", "b"])
        #expect(ProjectSort(field: .dueDate, ascending: false).sorted(projects).map(\.id) == ["d", "a", "c", "b"])
        #expect(ProjectSort.default.field == .lastActivity)
        #expect(!ProjectSort.default.ascending)
    }
}

@MainActor
@Suite("Project detail store")
struct ProjectDetailStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func makeStore(_ transport: MockTransport) -> ProjectDetailStore {
        transport.respond("GET", "/api/projects/p1", json: projectJSON)
        transport.respond(
            "GET", "/api/projects/p1/progress",
            json:
                #"{"progress":{"scope":11,"completed":4,"started":3,"percent":36},"by_assignee":[],"by_label":[],"history":[],"forecast":null}"#
        )
        transport.respond(
            "GET", "/api/projects/p1/activity",
            json:
                #"{"entries":[{"id":"a1","issue_id":"i1","issue_identifier":"ACME-1","issue_title":"x","issue_status":"done","actor_type":"member","actor_id":"u1","action":"created","details":{},"created_at":"2026-11-28T08:00:00Z"}],"next_cursor":"c1"}"#
        )
        transport.respond(
            "GET", "/api/projects/p1/resources",
            json:
                #"{"resources":[{"id":"r2","project_id":"p1","resource_type":"github_repo","resource_ref":{"url":"https://github.com/a/two"},"position":1},{"id":"r1","project_id":"p1","resource_type":"github_repo","resource_ref":{"url":"https://github.com/a/one"},"position":0}],"total":2}"#
        )
        transport.respond(
            "GET", "/api/projects/p1/members",
            json:
                #"{"members":[{"project_id":"p1","user_id":"u1","name":"Dana","email":"d@x","avatar_url":null}],"total":1,"manager_id":"u1"}"#
        )
        transport.respond("GET", "/api/projects/p1/subscription", json: #"{"subscribed":true}"#)
        return ProjectDetailStore(api: APIClient(server: server, transport: transport), projectID: "p1", insightsRefreshDelay: .zero)
    }

    @Test func refreshLoadsEverythingTheOverviewShows() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        #expect(store.project.value?.title == "Mobile launch")
        #expect(store.progress?.progress.percent == 36)
        #expect(store.activity.map(\.id) == ["a1"])
        #expect(store.hasMoreActivity)
        #expect(store.resources.map(\.id) == ["r1", "r2"])
        #expect(store.members.map(\.userID) == ["u1"])
        #expect(store.managerID == "u1")
        #expect(store.isSubscribed)
    }

    @Test func loadMoreAppendsOlderPagesWithoutDuplicates() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond(
            "GET", "/api/projects/p1/activity",
            json:
                #"{"entries":[{"id":"a1","issue_id":"i1","action":"created","created_at":"2026-11-28T08:00:00Z"},{"id":"a0","issue_id":"i1","action":"created","created_at":"2026-11-27T08:00:00Z"}],"next_cursor":null}"#
        )
        await store.loadMoreActivity()
        #expect(store.activity.map(\.id) == ["a1", "a0"])
        #expect(!store.hasMoreActivity)
        let last = try #require(transport.sentRequests.last?.url)
        #expect(last.query?.contains("before=c1") == true)
    }

    @Test func updateSendsPutAndShowsTheServerAnswer() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("PUT", "/api/projects/p1", json: projectJSON.replacingOccurrences(of: "Mobile launch", with: "Renamed"))
        var changed: [String] = []
        let tracking = ProjectDetailStore(
            api: APIClient(server: server, transport: transport), projectID: "p1", insightsRefreshDelay: .zero
        ) { changed.append($0.title) }
        #expect(await tracking.update(UpdateProjectRequest(title: "Renamed")))
        #expect(tracking.project.value?.title == "Renamed")
        #expect(changed == ["Renamed"])
        let put = try #require(transport.sentRequests.last { $0.httpMethod == "PUT" })
        #expect(put.jsonBody?["title"] == .string("Renamed"))

        transport.respond("PUT", "/api/projects/p1", status: 403, json: #"{"error":"guests cannot edit projects"}"#)
        #expect(await store.update(UpdateProjectRequest(title: "Nope")) == false)
        #expect(store.mutationError == "guests cannot edit projects")
        #expect(store.project.value?.title == "Mobile launch")
    }

    @Test func archiveRestoreAndDelete() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        let archived = projectJSON.replacingOccurrences(of: #""archived_at":null"#, with: #""archived_at":"2026-11-28T09:00:00Z""#)
            .replacingOccurrences(of: #""workflow_id":null"#, with: #""paused_autopilot_ids":["ap1"]"#)
        transport.respond("POST", "/api/projects/p1/archive", json: archived)
        #expect(await store.archive() == 1)
        #expect(store.project.value?.archivedAt != nil)

        transport.respond("POST", "/api/projects/p1/restore", json: projectJSON)
        #expect(await store.restore())
        #expect(store.project.value?.archivedAt == nil)

        transport.respond("DELETE", "/api/projects/p1", status: 204, json: "")
        #expect(await store.delete())
        #expect(store.isDeleted)
    }

    @Test func subscriptionRevertsWhenTheServerRefuses() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("DELETE", "/api/projects/p1/subscription", status: 500, json: #"{"message":"boom"}"#)
        await store.setSubscribed(false)
        #expect(store.isSubscribed)
        #expect(store.mutationError == "boom")
        transport.respond("DELETE", "/api/projects/p1/subscription", json: #"{"subscribed":false}"#)
        await store.setSubscribed(false)
        #expect(!store.isSubscribed)
    }

    @Test func membersOfAPrivateProjectAreAddedAndRemovedOneCallAtATime() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("POST", "/api/projects/p1/members", json: #"{"members":[],"manager_id":"u1"}"#)
        transport.respond("DELETE", "/api/projects/p1/members/u1", status: 204, json: "")
        #expect(await store.setMembers(["u2", "u3"]))
        let post = transport.sentRequests.first { $0.httpMethod == "POST" }
        #expect(post?.jsonBody?["user_ids"] == .array([.string("u2"), .string("u3")]))
        #expect(transport.sentRequests.contains { $0.httpMethod == "DELETE" && $0.url?.path == "/api/projects/p1/members/u1" })
    }

    @Test func resourcesAddAndRemoveWithRollback() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("DELETE", "/api/projects/p1/resources/r1", status: 500, json: #"{"message":"nope"}"#)
        await store.removeResource(store.resources[0])
        #expect(store.resources.map(\.id) == ["r1", "r2"])

        transport.respond(
            "POST", "/api/projects/p1/resources",
            json:
                #"{"id":"r3","project_id":"p1","resource_type":"local_directory","resource_ref":{"local_path":"/src","daemon_id":"d1"},"position":2}"#
        )
        let request = CreateProjectResourceRequest(
            resourceType: .localDirectory, resourceRef: .localDirectory(path: "/src ", daemonID: "d1"))
        #expect(await store.addResource(request))
        let post = transport.sentRequests.last { $0.httpMethod == "POST" }
        #expect(
            post?.jsonBody?["resource_ref"]
                == .object(["local_path": .string("/src"), "daemon_id": .string("d1"), "execution_mode": .string("in_place")]))
    }

    @Test func realtimeReplacesTheProjectAndRefreshesInsightsForItsIssues() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()

        let renamed = projectJSON.replacingOccurrences(of: "Mobile launch", with: "Live")
        await store.apply(RealtimeEvent(type: "project:updated", payloadData: Data(#"{"project":\#(renamed)}"#.utf8)))
        #expect(store.project.value?.title == "Live")

        let other = projectJSON.replacingOccurrences(of: #""id":"p1""#, with: #""id":"p2""#)
        await store.apply(RealtimeEvent(type: "project:updated", payloadData: Data(#"{"project":\#(other)}"#.utf8)))
        #expect(store.project.value?.id == "p1")

        let before = transport.sentRequests.count
        let issue = String(decoding: try Fixture.data("issue"), as: UTF8.self)
        await store.apply(RealtimeEvent(type: "issue:updated", payloadData: Data(#"{"issue":\#(issue)}"#.utf8)))
        #expect(transport.sentRequests.count == before)

        let inProject = issue.replacingOccurrences(of: #""project_id": "project-1""#, with: #""project_id": "p1""#)
        await store.apply(RealtimeEvent(type: "issue:updated", payloadData: Data(#"{"issue":\#(inProject)}"#.utf8)))
        #expect(
            transport.sentRequests.dropFirst(before).map { $0.url?.path ?? "" }.sorted() == [
                "/api/projects/p1/activity", "/api/projects/p1/progress",
            ])

        await store.apply(RealtimeEvent(type: "project:deleted", payload: .object(["project_id": .string("p1")])))
        #expect(store.isDeleted)
    }
}
