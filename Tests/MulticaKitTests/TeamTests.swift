import Foundation
import Testing

@testable import MulticaKit

private let agentJSON = #"""
    {"id":"ag1","workspace_id":"ws-1","runtime_id":"rt1","name":"Coder","description":"Ships","instructions":"Be brief",
     "avatar_url":null,"runtime_mode":"local","runtime_config":{},"custom_args":["--verbose"],"has_custom_env":true,
     "custom_env_key_count":2,"visibility":"workspace","permission_mode":"public_to",
     "invocation_targets":[{"target_type":"workspace","target_id":null}],"status":"working","max_concurrent_tasks":3,
     "model":"claude-sonnet-5","thinking_level":"high","owner_id":"u1",
     "skills":[{"id":"s1","name":"Review","description":"PR review"},{"id":"s2","name":"Deploy","description":"","enabled":false}],
     "created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-02T00:00:00Z","archived_at":null,"archived_by":null}
    """#

private func agent(
    _ id: String = "a", owner: String? = "u1", mode: AgentPermissionMode = .private, targets: [AgentInvocationTarget] = [],
    archived: Bool = false
)
    -> Agent
{
    Agent(
        id: id, workspaceID: "ws-1", name: id, archivedAt: archived ? .distantPast : nil, ownerID: owner, permissionMode: mode,
        invocationTargets: targets)
}

private func makeAPI() -> (APIClient, MockTransport) {
    let transport = MockTransport()
    let api = APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!), transport: transport)
    return (api, transport)
}

@Suite("Team models")
struct TeamModelTests {
    @Test func agentDecodesConfiguration() throws {
        let agent = try JSONDecoder.multica.decode(Agent.self, from: Data(agentJSON.utf8))
        #expect(agent.instructions == "Be brief")
        #expect(agent.ownerID == "u1")
        #expect(agent.status == .working)
        #expect(agent.customArgs == ["--verbose"])
        #expect(agent.hasCustomEnv && agent.customEnvKeyCount == 2)
        #expect(agent.isWorkspaceWide)
        #expect(agent.maxConcurrentTasks == 3)
        #expect(agent.skills.map(\.enabled) == [true, false])
        #expect(AgentAccess(agent: agent) == .workspace)
    }

    @Test func olderAgentPayloadsMapVisibility() throws {
        let json = #"{"id":"a","name":"Old","visibility":"workspace"}"#
        let agent = try JSONDecoder.multica.decode(Agent.self, from: Data(json.utf8))
        #expect(agent.permissionMode == .publicTo)
        #expect(agent.invocationTargets == [.workspace])
        #expect(agent.status == .idle)
        #expect(!agent.isRuntimeBound)
        let privateAgent = try JSONDecoder.multica.decode(Agent.self, from: Data(#"{"id":"b","name":"P"}"#.utf8))
        #expect(AgentAccess(agent: privateAgent) == .private)
    }

    @Test func accessMapsToWire() {
        #expect(AgentAccess.private.wire(memberIDs: ["u2"]) == (.private, []))
        #expect(AgentAccess.workspace.wire(memberIDs: []) == (.publicTo, [.workspace]))
        #expect(AgentAccess.members.wire(memberIDs: ["u2"]) == (.publicTo, [.member("u2")]))
        let restricted = agent(mode: .publicTo, targets: [.member("u2")])
        #expect(AgentAccess(agent: restricted) == .members)
    }

    @Test func squadAndMembersDecode() throws {
        let squad = try JSONDecoder.multica.decode(
            Squad.self,
            from: Data(#"{"id":"sq","name":"Mobile","leader_id":"ag1","creator_id":"u1","member_count":3,"handoff_mode":"direct"}"#.utf8))
        #expect(squad.leaderID == "ag1")
        #expect(squad.handoffMode == .direct)
        let legacy = try JSONDecoder.multica.decode(Squad.self, from: Data(#"{"id":"sq","name":"Mobile"}"#.utf8))
        #expect(legacy.handoffMode == .leader)
        let status = try JSONDecoder.multica.decode(
            SquadMemberStatusList.self,
            from: Data(
                #"{"members":[{"member_type":"agent","member_id":"ag1","status":"working","active_issues":[{"issue_id":"i1","identifier":"A-1","title":"T","issue_status":"todo"}],"last_active_at":null}]}"#
                    .utf8))
        #expect(status.members[0].activeIssues.first?.identifier == "A-1")
    }

    @Test func skillDecodesBodyAndFiles() throws {
        let json = #"""
            {"id":"s1","workspace_id":"ws-1","name":"Review","description":"PRs","content":"# Review","config":{"origin":{"source_url":"https://github.com/a/b"}},
             "files":[{"id":"f1","skill_id":"s1","path":"scripts/run.sh","content":"echo"}],"created_by":"u1"}
            """#
        let skill = try JSONDecoder.multica.decode(Skill.self, from: Data(json.utf8))
        #expect(skill.summary.name == "Review")
        #expect(skill.content == "# Review")
        #expect(skill.files.map(\.path) == ["scripts/run.sh"])
        #expect(skill.summary.sourceURL == "https://github.com/a/b")
    }

    @Test func runtimeDecodesWithDefaults() throws {
        let runtime = try JSONDecoder.multica.decode(
            AgentRuntime.self,
            from: Data(
                #"{"id":"rt","name":"Claude (studio)","custom_name":" Studio ","provider":"claude","status":"online","metadata":{"cli_version":"1.2.0"}}"#
                    .utf8))
        #expect(runtime.displayName == "Studio")
        #expect(runtime.visibility == "private")
        #expect(runtime.cliVersion == "1.2.0")
        #expect(!runtime.isCloud)
    }
}

@Suite("Team permissions")
struct TeamPermissionTests {
    @Test func agentEditIsOwnerOrAdmin() {
        let owned = agent(owner: "u1")
        #expect(TeamPermissions(userID: "u1", role: .member).canEdit(owned))
        #expect(!TeamPermissions(userID: "u2", role: .member).canEdit(owned))
        #expect(TeamPermissions(userID: "u2", role: .admin).canEdit(owned))
        #expect(!TeamPermissions(userID: "u1", role: .guest).canEdit(owned))
    }

    @Test func adminsDoNotBypassPrivateAgents() {
        let admin = TeamPermissions(userID: "u2", role: .admin)
        #expect(!admin.canInvoke(agent(owner: "u1", mode: .private)))
        #expect(admin.canInvoke(agent(owner: "u1", mode: .publicTo, targets: [.workspace])))
        #expect(TeamPermissions(userID: "u3", role: .member).canInvoke(agent(owner: "u1", mode: .publicTo, targets: [.member("u3")])))
        #expect(!TeamPermissions(userID: "u4", role: .member).canInvoke(agent(owner: "u1", mode: .publicTo, targets: [.member("u3")])))
    }

    @Test func skillsSquadsAndRuntimes() {
        let member = TeamPermissions(userID: "u1", role: .member)
        #expect(member.canEdit(SkillSummary(id: "s", name: "S", createdBy: "u1")))
        #expect(!member.canEdit(SkillSummary(id: "s", name: "S", createdBy: "u2")))
        #expect(member.canManage(Squad(id: "q", name: "Q", creatorID: "u1")))
        #expect(!member.canManage(Squad(id: "q", name: "Q", creatorID: "u2")))
        #expect(TeamPermissions(userID: "u1", role: .owner).canManage(Squad(id: "q", name: "Q", creatorID: "u2")))
        #expect(!member.canDelete(AgentRuntime(id: "r", name: "R", ownerID: "u2")))
        #expect(member.canBind(to: AgentRuntime(id: "r", name: "R", ownerID: "u2", visibility: "public")))
        #expect(member.canBind(to: AgentRuntime(id: "r", name: "R", ownerID: "u2", sharedWith: ["u1"])))
        #expect(!member.canBind(to: AgentRuntime(id: "r", name: "R", ownerID: "u2")))
        #expect(!TeamPermissions(userID: "u1", role: .guest).canCreate)
    }
}

@Suite("Agent list")
struct AgentListTests {
    @Test func scopesFollowTheWebPage() {
        let agents = [agent("a", owner: "u1"), agent("b", owner: "u2"), agent("c", owner: "u1", archived: true)]
        #expect(AgentListStore.filter(agents, scope: .mine, userID: "u1").map(\.id) == ["a"])
        #expect(AgentListStore.filter(agents, scope: .all, userID: "u1").map(\.id) == ["a", "b"])
        #expect(AgentListStore.filter(agents, scope: .archived, userID: "u1").map(\.id) == ["c"])
    }

    @Test func dailySeriesFillsMissingDays() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-11-28T15:00:00Z"))
        let buckets = [
            AgentActivityBucket(
                agentID: "a", bucketAt: try #require(ISO8601DateFormatter().date(from: "2026-11-28T00:00:00Z")), taskCount: 3,
                failedCount: 1),
            AgentActivityBucket(
                agentID: "a", bucketAt: try #require(ISO8601DateFormatter().date(from: "2026-11-25T00:00:00Z")), taskCount: 2),
            AgentActivityBucket(
                agentID: "a", bucketAt: try #require(ISO8601DateFormatter().date(from: "2026-11-10T00:00:00Z")), taskCount: 9),
        ]
        let series = AgentListStore.dailySeries(buckets, days: 7, now: now)
        #expect(series.map(\.taskCount) == [0, 0, 0, 2, 0, 0, 3])
        #expect(series.last?.completedCount == 2)
    }

    @MainActor
    @Test func refreshLoadsArchivedCountsAndActivity() async throws {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/agents", json: "[\(agentJSON)]")
        transport.respond("GET", "/api/agent-run-counts", json: #"[{"agent_id":"ag1","run_count":42}]"#)
        transport.respond(
            "GET", "/api/agent-activity-30d",
            json:
                #"[{"agent_id":"ag1","bucket_at":"2026-11-28T00:00:00Z","task_count":4,"failed_count":0,"completed_count":4,"cancelled_count":0}]"#
        )
        let store = AgentListStore(api: api, userID: "u1")
        await store.refresh()
        #expect(store.count(.mine) == 1)
        #expect(store.runCounts["ag1"] == 42)
        #expect(store.activity["ag1"]?.count == 1)
        let request = try #require(transport.sentRequests.first { $0.url?.path == "/api/agents" })
        #expect(request.url?.query == "include_archived=true")
    }
}

@Suite("Agent detail")
struct AgentDetailTests {
    @MainActor
    @Test func updateSendsOnlyChangedFields() async throws {
        let (api, transport) = makeAPI()
        transport.respond("PUT", "/api/agents/ag1", json: agentJSON)
        let store = AgentDetailStore(api: api, agentID: "ag1")
        let saved = await store.update(UpdateAgentRequest(instructions: "Be brief", customArgs: ["--verbose"]))
        #expect(saved)
        let body = try #require(transport.sentRequests.last?.jsonBody)
        #expect(Set(body.keys) == ["instructions", "custom_args"])
        #expect(store.agent.value?.instructions == "Be brief")
    }

    @MainActor
    @Test func envRevealAndSaveUseTheAuditedRoute() async throws {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/agents/ag1/env", json: #"{"agent_id":"ag1","custom_env":{"TOKEN":"abc"}}"#)
        transport.respond("PUT", "/api/agents/ag1/env", json: #"{"agent_id":"ag1","custom_env":{"TOKEN":"abc","MODE":"fast"}}"#)
        transport.respond("GET", "/api/agents/ag1", json: agentJSON)
        let store = AgentDetailStore(api: api, agentID: "ag1")
        #expect(store.env == nil)
        await store.revealEnv()
        #expect(store.env == ["TOKEN": "abc"])
        #expect(await store.saveEnv(["TOKEN": "abc", "MODE": "fast"]))
        let put = try #require(transport.sentRequests.first { $0.httpMethod == "PUT" })
        #expect(put.jsonBody?["custom_env"] == .object(["TOKEN": .string("abc"), "MODE": .string("fast")]))
    }

    @MainActor
    @Test func skillToggleRollsBackOnFailure() async throws {
        let (api, transport) = makeAPI()
        transport.respond("PUT", "/api/agents/ag1/skills/s1/enabled", status: 403, json: #"{"message":"nope"}"#)
        let initial = try JSONDecoder.multica.decode(Agent.self, from: Data(agentJSON.utf8))
        let store = AgentDetailStore(api: api, agentID: "ag1", initial: initial)
        await store.setSkill("s1", enabled: false)
        #expect(store.agent.value?.skills.first?.enabled == true)
        #expect(store.mutationError == "nope")
    }

    @Test func envEntriesAndArgs() {
        let entries = [EnvEntry(key: " A ", value: "1"), EnvEntry(key: "", value: "x"), EnvEntry(key: "B", value: "2")]
        #expect(EnvEntry.map(from: entries) == ["A": "1", "B": "2"])
        #expect(EnvEntry.entries(from: ["Z": "1", "A": "2"]).map(\.key) == ["A", "Z"])
        #expect(EnvEntry.isValidKey("API_KEY_2"))
        #expect(!EnvEntry.isValidKey("2KEY"))
        #expect(!EnvEntry.isValidKey("MY-KEY"))
        #expect(CustomArgs.parse("--a\n\n  --b 1  \n") == ["--a", "--b 1"])
    }
}

@Suite("Agent builder")
struct AgentBuilderTests {
    @Test func mergesTheDraftBlockAndDropsUnknownIDs() throws {
        let reply = """
            Here's a first pass.
            <agent_draft>{"name":"Triage Bot","description":"Sorts new issues","instructions":"Line one
            Line two","skill_ids":["s1","nope"],"permission_scope":"members","member_ids":["u2","ghost"]}</agent_draft>
            """
        let draft = try #require(AgentDraft().merging(reply: reply, validSkillIDs: ["s1"], validMemberIDs: ["u2"]))
        #expect(draft.name == "Triage Bot")
        #expect(draft.instructions == "Line one\nLine two")
        #expect(draft.skillIDs == ["s1"])
        #expect(draft.access == .members)
        #expect(draft.memberIDs == ["u2"])
        #expect(AgentDraft.strippingDraft(from: reply) == "Here's a first pass.")
        #expect(AgentDraft().merging(reply: "no draft here", validSkillIDs: [], validMemberIDs: []) == nil)
    }

    @Test func builderInputRoundTripsTheRequest() {
        var draft = AgentDraft()
        draft.name = "Bot"
        let input = draft.builderInput(
            request: "Make it review PRs", runtime: AgentRuntime(id: "rt1", name: "Claude", provider: "claude"),
            skills: [SkillSummary(id: "s1", name: "Review")], members: [])
        #expect(input.hasPrefix(AgentDraft.builderInputPrefix))
        #expect(input.contains(#""id" : "rt1""#))
        #expect(AgentDraft.decodeBuilderInput(input) == "Make it review PRs")
        #expect(AgentDraft.decodeBuilderInput("plain") == "plain")
    }

    @Test func createRequestTrimsAndMapsAccess() throws {
        var draft = AgentDraft()
        draft.name = "  Bot "
        draft.description = "  "
        draft.access = .private
        let request = draft.createRequest(runtimeID: "rt1")
        #expect(request.name == "Bot")
        #expect(request.description == nil)
        #expect(request.permissionMode == .private)
        #expect(request.invocationTargets == [])
        let body = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(request))
        #expect(body["runtime_id"] == .string("rt1"))
        #expect(body["skill_ids"] == nil)
    }

    @MainActor
    @Test func storeAppliesTheNewestReplyOnce() async throws {
        let (api, transport) = makeAPI()
        transport.respond("POST", "/api/agent-builder/sessions", json: #"{"session_id":"cs1","builder_agent_id":"sys","runtime_id":"rt1"}"#)
        transport.respond("POST", "/api/chat/sessions/cs1/messages", json: #"{"message_id":"m1","task_id":"t1"}"#)
        transport.respond(
            "GET", "/api/chat/sessions/cs1/messages",
            json: #"""
                [{"id":"m1","chat_session_id":"cs1","role":"user","content":"MULTICA_AGENT_BUILDER_INPUT\n{\"user_request\":\"hi\"}","created_at":"2026-11-28T00:00:00Z"},
                 {"id":"m2","chat_session_id":"cs1","role":"assistant","content":"Done <agent_draft>{\"name\":\"Bot\"}</agent_draft>","created_at":"2026-11-28T00:00:01Z"}]
                """#)
        let store = AgentBuilderStore(api: api)
        await store.start(runtime: AgentRuntime(id: "rt1", name: "Claude"), skills: [], members: [])
        #expect(await store.send("hi"))
        #expect(store.draft.name == "Bot")
        #expect(!store.isAwaitingReply)
        #expect(store.transcript.map(\.text) == ["hi", "Done"])
        store.draft.name = "Edited"
        await store.refresh()
        #expect(store.draft.name == "Edited")
    }
}

@Suite("Squads")
struct SquadStoreTests {
    @MainActor
    @Test func rosterPutsTheLeaderFirstAndRemovalSendsTheActor() async throws {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/squads/sq", json: #"{"id":"sq","name":"Mobile","leader_id":"ag2","creator_id":"u1"}"#)
        transport.respond(
            "GET", "/api/squads/sq/members",
            json: #"""
                [{"id":"m1","squad_id":"sq","member_type":"member","member_id":"u1","role":""},
                 {"id":"m2","squad_id":"sq","member_type":"agent","member_id":"ag1","role":"reviewer"},
                 {"id":"m3","squad_id":"sq","member_type":"agent","member_id":"ag2","role":""}]
                """#)
        transport.respond("GET", "/api/squads/sq/members/status", json: #"{"members":[]}"#)
        transport.respond("DELETE", "/api/squads/sq/members", json: "{}")
        let store = SquadDetailStore(api: api, squadID: "sq")
        await store.refresh()
        #expect(store.roster { $0.id }.map(\.memberID) == ["ag2", "ag1", "u1"])
        let reviewer = try #require(store.members.first { $0.memberID == "ag1" })
        await store.remove(reviewer)
        #expect(store.members.count == 2)
        let body = try #require(transport.sentRequests.last?.jsonBody)
        #expect(body["member_type"] == .string("agent"))
        #expect(body["member_id"] == .string("ag1"))
    }
}

@Suite("Usage")
struct UsageTests {
    @Test func pricingResolvesCanonicalSpellings() {
        let sonnet = ModelPricing.resolve(model: "claude-sonnet-5")
        #expect(sonnet != nil)
        #expect(ModelPricing.resolve(model: "anthropic/claude-sonnet-5") == sonnet)
        #expect(ModelPricing.resolve(model: "claude-sonnet-5[1m]") == sonnet)
        #expect(ModelPricing.resolve(model: "us.anthropic.claude-sonnet-5-v1:0") == sonnet)
        #expect(ModelPricing.resolve(model: "claude-sonnet-5", provider: "claude") == sonnet)
        #expect(ModelPricing.resolve(model: "totally-unknown") == nil)
        #expect(ModelPricing.stripDate("claude-sonnet-5-20260101") == "claude-sonnet-5")
    }

    @Test func costAddsProviderChargesToEstimates() throws {
        let pricing = try #require(ModelPricing.resolve(model: "claude-sonnet-5"))
        let estimated = UsageRow(model: "claude-sonnet-5", inputTokens: 1_000_000, outputTokens: 0)
        #expect(abs(estimated.estimatedCost - pricing.input) < 1e-9)
        let split = UsageRow(
            model: "claude-sonnet-5", inputTokens: 2_000_000, costUSDTicks: 10_000_000_000, uncostedInputTokens: 1_000_000,
            uncostedOutputTokens: 0, uncostedCacheReadTokens: 0, uncostedCacheWriteTokens: 0)
        #expect(abs(split.estimatedCost - (1 + pricing.input)) < 1e-9)
        let priced = UsageRow(model: "claude-sonnet-5", inputTokens: 2_000_000, costUSDTicks: 5_000_000_000)
        #expect(abs(priced.estimatedCost - 0.5) < 1e-9)
        #expect(UsageRow(model: "mystery", inputTokens: 5, costUSDTicks: 20_000_000_000).estimatedCost == 2)
    }

    @Test func summariesFillDaysAndRankAgents() throws {
        let today = try #require(ISO8601DateFormatter().date(from: "2026-11-28T12:00:00Z"))
        let utc = try #require(TimeZone(identifier: "UTC"))
        let rows = [
            UsageRow(date: "2026-11-28", model: "mystery", inputTokens: 10, costUSDTicks: 10_000_000_000, taskCount: 1),
            UsageRow(date: "2026-11-26", model: "mystery", outputTokens: 5, taskCount: 2),
        ]
        let daily = UsageSummary.daily(rows, days: 3, today: today, timeZone: utc)
        #expect(daily.map(\.key) == ["2026-11-26", "2026-11-27", "2026-11-28"])
        #expect(daily.map(\.tokens) == [5, 0, 10])
        #expect(UsageSummary.total(rows).tasks == 3)

        let byAgent = UsageSummary.byAgent([
            UsageRow(agentID: "a", model: "m", inputTokens: 5),
            UsageRow(agentID: "b", model: "m", costUSDTicks: 10_000_000_000),
            UsageRow(agentID: "a", model: "m", outputTokens: 5),
        ])
        #expect(byAgent.map(\.key) == ["b", "a"])
        #expect(byAgent[1].tokens == 10)
        let hours = UsageSummary.byHour([UsageRow(hour: 13, model: "m", inputTokens: 7), UsageRow(hour: 99, model: "m")])
        #expect(hours.count == 24)
        #expect(hours[13].tokens == 7)
    }

    @MainActor
    @Test func dashboardComputesOutcomes() async {
        let (api, transport) = makeAPI()
        transport.respond(
            "GET", "/api/dashboard/usage/daily",
            json:
                #"[{"date":"2026-11-28","provider":"claude","model":"claude-sonnet-5","input_tokens":100,"output_tokens":50,"cache_read_tokens":0,"cache_write_tokens":0,"task_count":2}]"#
        )
        transport.respond(
            "GET", "/api/dashboard/usage/by-agent",
            json:
                #"[{"agent_id":"ag1","model":"claude-sonnet-5","input_tokens":100,"output_tokens":50,"cache_read_tokens":0,"cache_write_tokens":0,"task_count":2}]"#
        )
        transport.respond(
            "GET", "/api/dashboard/agent-runtime",
            json: #"[{"agent_id":"ag1","total_seconds":120,"task_count":2,"failed_count":1,"cancelled_count":0}]"#)
        transport.respond(
            "GET", "/api/dashboard/runtime/daily",
            json: #"[{"date":"2026-11-28","total_seconds":120,"task_count":2,"failed_count":1,"cancelled_count":0}]"#)
        transport.respond(
            "GET", "/api/dashboard/failures/by-agent",
            json: #"[{"agent_id":"ag1","failure_reason":"","task_count":3},{"agent_id":"ag1","failure_reason":"timeout","task_count":1}]"#)
        let store = UsageDashboardStore(api: api)
        await store.refresh()
        #expect(store.total.tokens == 150)
        #expect(store.runs == 2)
        #expect(store.totalSeconds == 120)
        #expect(store.successRate == 0.75)
        #expect(store.failureReasons.first?.reason == "timeout")
        #expect(store.agentPoints.first?.key == "ag1")
        let query = transport.sentRequests.first { $0.url?.path == "/api/dashboard/usage/daily" }?.url?.query ?? ""
        #expect(query.contains("days=30"))
        #expect(query.contains("tz="))
    }
}

@Suite("Runtimes")
struct RuntimeStoreTests {
    @MainActor
    @Test func localSkillsPollUntilTheDaemonAnswers() async {
        let (api, transport) = makeAPI()
        transport.respond(
            "POST", "/api/runtimes/rt1/local-skills", json: #"{"id":"q1","runtime_id":"rt1","status":"pending","supported":true}"#)
        transport.respond(
            "GET", "/api/runtimes/rt1/local-skills/q1",
            json:
                #"{"id":"q1","runtime_id":"rt1","status":"completed","supported":true,"skills":[{"key":"b","name":"Beta","source_path":"~/.claude/skills/b","provider":"claude","file_count":2},{"key":"a","name":"Alpha","source_path":"x","provider":"claude","file_count":1}]}"#
        )
        let store = RuntimeDetailStore(api: api, runtime: AgentRuntime(id: "rt1", name: "Claude"), pollInterval: .milliseconds(1))
        await store.loadLocalSkills()
        guard case .loaded(let skills) = store.localSkills else {
            Issue.record("expected skills, got \(store.localSkills)")
            return
        }
        #expect(skills.map(\.name) == ["Alpha", "Beta"])
    }

    @MainActor
    @Test func offlineRuntimesDontAsk() async {
        let (api, transport) = makeAPI()
        let store = RuntimeDetailStore(api: api, runtime: AgentRuntime(id: "rt1", name: "Claude", status: "offline"))
        await store.loadLocalSkills()
        if case .failed = store.localSkills {} else { Issue.record("expected failure") }
        #expect(transport.sentRequests.isEmpty)
    }

    @MainActor
    @Test func importReportsConflicts() async throws {
        let (api, transport) = makeAPI()
        transport.respond(
            "POST", "/api/runtimes/rt1/local-skills/import",
            json:
                #"{"id":"imp","runtime_id":"rt1","skill_key":"a","status":"conflict","conflict":{"existing_skill_id":"s9","can_overwrite":true}}"#
        )
        let store = RuntimeDetailStore(api: api, runtime: AgentRuntime(id: "rt1", name: "Claude"), pollInterval: .milliseconds(1))
        let result = await store.importSkill(RuntimeLocalSkill(key: "a", name: "Alpha"))
        #expect(result?.conflict?.existingSkillID == "s9")
        #expect(store.mutationError == nil)
        let body = try #require(transport.sentRequests.last?.jsonBody)
        #expect(body["skill_key"] == .string("a"))
        #expect(body["supports_conflict"] == .bool(true))
    }

    @MainActor
    @Test func skillsStoreImportsAndDeletes() async {
        let (api, transport) = makeAPI()
        transport.respond("POST", "/api/skills/import", json: #"{"id":"s1","name":"Imported","content":"x","files":[]}"#)
        transport.respond("DELETE", "/api/skills/s1", json: "")
        let store = SkillsStore(api: api)
        let skill = await store.importSkill(url: " https://github.com/a/b ")
        #expect(skill?.summary.name == "Imported")
        #expect(transport.sentRequests.last?.jsonBody?["url"] == .string("https://github.com/a/b"))
        #expect(store.skills().count == 1)
        #expect(await store.delete(SkillSummary(id: "s1", name: "Imported")))
        #expect(store.skills().isEmpty)
    }
}
