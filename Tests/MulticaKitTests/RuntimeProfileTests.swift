import Foundation
import Testing

@testable import MulticaKit

private func makeAPI() -> (APIClient, MockTransport) {
    let transport = MockTransport()
    let api = APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!), transport: transport)
    return (api, transport)
}

private let profileJSON = #"""
    {"id":"p1","workspace_id":"ws","daemon_id":"d1","display_name":"Claude Sandbox","protocol_family":"claude","runtime_type":"claude","command_name":"claude-sandbox","description":"Locked down","fixed_args":["--sandbox","read only"],"visibility":"workspace","created_by":"u1","enabled":true,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}
    """#

@Suite("Runtime profile models")
struct RuntimeProfileModelTests {
    @Test func profileDecodes() throws {
        let profile = try JSONDecoder.multica.decode(RuntimeProfile.self, from: Data(profileJSON.utf8))
        #expect(profile.displayName == "Claude Sandbox")
        #expect(profile.fixedArgs == ["--sandbox", "read only"])
        #expect(profile.commandLine == #"claude-sandbox --sandbox "read only""#)
        #expect(profile.daemonID == "d1")
    }

    @Test func olderProfilesFallBackToTheirFamily() throws {
        let json = #"{"id":"p","display_name":"X","protocol_family":"codex","command_name":"x","fixed_args":null}"#
        let profile = try JSONDecoder.multica.decode(RuntimeProfile.self, from: Data(json.utf8))
        #expect(profile.runtimeType == "codex")
        #expect(profile.fixedArgs.isEmpty)
        #expect(profile.enabled)
    }

    @Test func runtimeCarriesItsProfile() throws {
        let json = #"{"id":"r","name":"Sandbox (studio)","profile_id":"p1","visibility":"private","shared_with":["u2"]}"#
        let runtime = try JSONDecoder.multica.decode(AgentRuntime.self, from: Data(json.utf8))
        #expect(runtime.isCustom)
        #expect(RuntimeAccessScope(runtime) == .members)
        #expect(RuntimeAccessScope(AgentRuntime(id: "r", name: "R")) == .private)
        #expect(RuntimeAccessScope(AgentRuntime(id: "r", name: "R", visibility: "public")) == .public)
    }

    @Test func commandLinesSplitLikeTheWeb() {
        #expect(
            RuntimeCommandLine.parse(#"claude --model "opus 4" 'a b' x\ y"#)
                == .success(.init(commandName: "claude", fixedArgs: ["--model", "opus 4", "a b", "x y"])))
        #expect(RuntimeCommandLine.parse("   ") == .failure(.empty))
        #expect(RuntimeCommandLine.parse(#"claude "open"#) == .failure(.unclosedQuote))
        #expect(RuntimeCommandLine.parse(#"claude \"#) == .failure(.trailingEscape))
        #expect(RuntimeCommandLine.parse("claude | tee log") == .failure(.shellSyntax))
        #expect(RuntimeCommandLine.parse("claude --home $HOME") == .failure(.shellExpansion))
        #expect(RuntimeCommandLine.parse(#"claude "$HOME""#) == .failure(.shellExpansion))
        #expect(RuntimeCommandLine.parse("claude '$HOME'") == .success(.init(commandName: "claude", fixedArgs: ["$HOME"])))
        #expect(RuntimeCommandLine.parse(#"claude """#) == .success(.init(commandName: "claude", fixedArgs: [""])))
    }

    @Test func formattingRoundTrips() {
        let args = ["--flag", "two words", #"quote"inside"#, "$literal", ""]
        let line = RuntimeCommandLine.format(commandName: "cli", fixedArgs: args)
        #expect(line == #"cli --flag "two words" "quote\"inside" "\$literal""#)
        #expect(RuntimeCommandLine.parse(line) == .success(.init(commandName: "cli", fixedArgs: Array(args.dropLast()))))
    }

    @Test func draftsBuildRequests() throws {
        var draft = RuntimeProfileDraft(displayName: "  ", commandLine: "claude", runtimeType: "claude")
        #expect(draft.problem != nil)
        #expect(draft.createRequest() == nil)
        draft.displayName = " Sandbox "
        draft.commandLine = "claude --safe"
        draft.daemonID = "d1"
        let create = try #require(draft.createRequest())
        #expect(
            create
                == CreateRuntimeProfileRequest(
                    daemonID: "d1", displayName: "Sandbox", runtimeType: "claude", commandName: "claude", fixedArgs: ["--safe"],
                    description: nil))

        let bound = RuntimeProfile(id: "p", daemonID: "d1", displayName: "Sandbox", commandName: "claude", description: "Old")
        var edit = RuntimeProfileDraft(profile: bound)
        edit.description = ""
        edit.daemonID = "d2"
        let update = try #require(edit.updateRequest(for: bound))
        #expect(update.daemonID == nil)
        #expect(update.description == "")

        let unbound = RuntimeProfile(id: "p", displayName: "Sandbox", commandName: "claude")
        var bind = RuntimeProfileDraft(profile: unbound)
        bind.daemonID = "d2"
        #expect(bind.updateRequest(for: unbound)?.daemonID == "d2")
    }

    @Test func catalogOrdersEnabledThenRecent() {
        let old = RuntimeProfile(id: "a", displayName: "A", commandName: "a", updatedAt: Date(timeIntervalSince1970: 10))
        let new = RuntimeProfile(id: "b", displayName: "B", commandName: "b", updatedAt: Date(timeIntervalSince1970: 20))
        let off = RuntimeProfile(id: "c", displayName: "C", commandName: "c", enabled: false, updatedAt: Date(timeIntervalSince1970: 30))
        #expect([off, old, new].catalogOrdered().map(\.id) == ["b", "a", "c"])
    }

    @Test func permissions() {
        let admin = TeamPermissions(userID: "u1", role: .admin)
        let member = TeamPermissions(userID: "u2", role: .member)
        let custom = AgentRuntime(id: "r", name: "R", ownerID: "u2", profileID: "p")
        #expect(admin.canManageRuntimeProfiles)
        #expect(!member.canManageRuntimeProfiles)
        #expect(admin.canDelete(custom))
        #expect(!member.canDelete(custom))
        #expect(member.canShare(custom))
        #expect(!admin.canShare(custom))
    }
}

@Suite("Runtime profile and access stores")
struct RuntimeProfileStoreTests {
    @MainActor
    @Test func createsAndSorts() async throws {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/workspaces/ws/runtime-profiles", json: #"{"runtime_profiles":[]}"#)
        transport.respond("POST", "/api/workspaces/ws/runtime-profiles", status: 201, json: profileJSON)
        let store = RuntimeProfilesStore(api: api, workspaceID: "ws")
        await store.refresh()
        let saved = await store.save(
            RuntimeProfileDraft(displayName: "Claude Sandbox", commandLine: #"claude-sandbox --sandbox "read only""#))
        #expect(saved?.id == "p1")
        #expect(store.profiles.map(\.id) == ["p1"])
        let body = try #require(transport.sentRequests.last?.jsonBody)
        #expect(body["command_name"] == .string("claude-sandbox"))
        #expect(body["fixed_args"] == .array([.string("--sandbox"), .string("read only")]))
        #expect(body["runtime_type"] == .string("claude"))
        #expect(body["description"] == nil)
    }

    @MainActor
    @Test func duplicateNamesExplainThemselves() async {
        let (api, transport) = makeAPI()
        transport.respond(
            "POST", "/api/workspaces/ws/runtime-profiles", status: 409,
            json: #"{"error":"a runtime profile with this display_name already exists"}"#)
        let store = RuntimeProfilesStore(api: api, workspaceID: "ws")
        #expect(await store.save(RuntimeProfileDraft(displayName: "X", commandLine: "x")) == nil)
        #expect(store.mutationError?.contains("already exists") == true)
    }

    @MainActor
    @Test func invalidDraftsNeverReachTheServer() async {
        let (api, transport) = makeAPI()
        let store = RuntimeProfilesStore(api: api, workspaceID: "ws")
        #expect(await store.save(RuntimeProfileDraft(displayName: "X", commandLine: "x | y")) == nil)
        #expect(store.mutationError != nil)
        #expect(transport.sentRequests.isEmpty)
    }

    @MainActor
    @Test func deleteRollsBackWhenAgentsAreBound() async {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/workspaces/ws/runtime-profiles", json: #"{"runtime_profiles":[\#(profileJSON)]}"#)
        transport.respond(
            "DELETE", "/api/workspaces/ws/runtime-profiles/p1", status: 409,
            json: #"{"error":"cannot delete: 1 active agent(s) are still bound","code":"runtime_profile_has_active_agents"}"#)
        let store = RuntimeProfilesStore(api: api, workspaceID: "ws")
        await store.refresh()
        let profile = store.profiles[0]
        #expect(await store.delete(profile) == false)
        #expect(store.profiles.map(\.id) == ["p1"])
        #expect(store.mutationError?.contains("still bound") == true)

        transport.respond("DELETE", "/api/workspaces/ws/runtime-profiles/p1", status: 204, json: "")
        #expect(await store.delete(profile))
        #expect(store.profiles.isEmpty)
    }

    @MainActor
    @Test func realtimeRefreshes() async {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/workspaces/ws/runtime-profiles", json: #"{"runtime_profiles":[\#(profileJSON)]}"#)
        let store = RuntimeProfilesStore(api: api, workspaceID: "ws")
        await store.apply(RealtimeEvent(type: "issue:updated"))
        #expect(transport.sentRequests.isEmpty)
        await store.apply(RealtimeEvent(type: "daemon:register"))
        #expect(store.profiles.count == 1)
    }

    @MainActor
    @Test func sharingUpdatesAndReportsBack() async throws {
        let (api, transport) = makeAPI()
        transport.respond(
            "PATCH", "/api/runtimes/r1", json: #"{"id":"r1","name":"R","owner_id":"u1","visibility":"private","shared_with":["u2","u3"]}"#)
        var reported: AgentRuntime?
        let store = RuntimeAccessStore(api: api, runtime: AgentRuntime(id: "r1", name: "R", ownerID: "u1")) { reported = $0 }
        await store.setAccess(.members, members: ["u3", "u2", "u1"])
        #expect(store.scope == .members)
        #expect(reported?.sharedWith == ["u2", "u3"])
        let body = try #require(transport.sentRequests.last?.jsonBody)
        #expect(body["visibility"] == .string("private"))
        #expect(body["shared_with"] == .array([.string("u3"), .string("u2")]))
    }

    @MainActor
    @Test func emptyMemberListIsRefused() async {
        let (api, transport) = makeAPI()
        let store = RuntimeAccessStore(api: api, runtime: AgentRuntime(id: "r1", name: "R", ownerID: "u1"))
        await store.setAccess(.members, members: ["u1"])
        #expect(store.mutationError != nil)
        #expect(transport.sentRequests.isEmpty)
    }

    @MainActor
    @Test func failuresRollBack() async {
        let (api, transport) = makeAPI()
        transport.respond("PATCH", "/api/runtimes/r1", status: 403, json: #"{"error":"only the runtime owner can change its visibility"}"#)
        let store = RuntimeAccessStore(api: api, runtime: AgentRuntime(id: "r1", name: "R", ownerID: "u1", visibility: "public"))
        await store.setAccess(.private)
        #expect(store.scope == .public)
        #expect(store.mutationError == "only the runtime owner can change its visibility")
    }

    @MainActor
    @Test func restrictingAccessInUseNeedsConfirmation() async throws {
        let (api, transport) = makeAPI()
        transport.respond(
            "PATCH", "/api/runtimes/r1", status: 409,
            json:
                #"{"error":"review first","code":"runtime_has_nonowner_dependents","nonowner_agents":[{"id":"a1","name":"Helper"}],"active_task_ids":["t1"]}"#
        )
        transport.respond(
            "POST", "/api/runtimes/r1/revoke-workspace-access", status: 409,
            json:
                #"{"error":"changed","code":"runtime_access_revocation_plan_changed","nonowner_agents":[{"id":"a1","name":"Helper"},{"id":"a2","name":"Other"}],"active_task_ids":[]}"#
        )
        var reported: AgentRuntime?
        let store = RuntimeAccessStore(api: api, runtime: AgentRuntime(id: "r1", name: "R", ownerID: "u1", visibility: "public")) {
            reported = $0
        }
        await store.setAccess(.members, members: ["u2"])
        #expect(store.scope == .public)
        #expect(store.pendingRevocation?.agents.map(\.name) == ["Helper"])
        #expect(store.mutationError == nil)

        #expect(await store.confirmRevocation() == false)
        #expect(store.planChanged)
        #expect(store.pendingRevocation?.agents.count == 2)
        let stale = try #require(transport.sentRequests.last?.jsonBody)
        #expect(stale["expected_nonowner_agent_ids"] == .array([.string("a1")]))
        #expect(stale["expected_task_ids"] == .array([.string("t1")]))
        #expect(stale["shared_with"] == .array([.string("u2")]))

        transport.respond(
            "POST", "/api/runtimes/r1/revoke-workspace-access",
            json:
                #"{"runtime":{"id":"r1","name":"R","owner_id":"u1","visibility":"private","shared_with":["u2"]},"agents_unbound":2,"tasks_cancelled":0,"autopilots_paused":0}"#
        )
        #expect(await store.confirmRevocation())
        #expect(store.pendingRevocation == nil)
        #expect(store.scope == .members)
        #expect(reported?.sharedWith == ["u2"])
    }

    @MainActor
    @Test func otherConflictsAreErrors() async {
        let (api, transport) = makeAPI()
        transport.respond(
            "PATCH", "/api/runtimes/r1", status: 409,
            json: #"{"error":"the Qoder runtime is always shared with the workspace","code":"runtime_managed_by_connection"}"#)
        let store = RuntimeAccessStore(api: api, runtime: AgentRuntime(id: "r1", name: "R", ownerID: "u1", visibility: "public"))
        await store.setAccess(.private)
        #expect(store.pendingRevocation == nil)
        #expect(store.mutationError == "the Qoder runtime is always shared with the workspace")
    }

    @MainActor
    @Test func runtimeListTakesUpdatesAndProfileDeletes() async {
        let (api, transport) = makeAPI()
        transport.respond(
            "GET", "/api/runtimes",
            json: #"[{"id":"r1","name":"A","status":"online"},{"id":"r2","name":"B","status":"online","profile_id":"p1"}]"#)
        let store = RuntimesStore(api: api)
        await store.refresh()
        store.replace(AgentRuntime(id: "r1", name: "A", visibility: "public"))
        #expect(store.runtime(id: "r1")?.visibility == "public")
        store.removeRuntimes(ofProfile: "p1")
        #expect(store.runtimes.map(\.id) == ["r1"])
    }

    @Test func machinesComeFromLocalRuntimes() {
        let machines = RuntimeMachine.machines(from: [
            AgentRuntime(id: "a", daemonID: "d1", name: "Claude (studio.local)"),
            AgentRuntime(id: "b", daemonID: "d1", name: "Codex (studio.local)"),
            AgentRuntime(id: "c", daemonID: nil, name: "Cloud", runtimeMode: "cloud"),
        ])
        #expect(machines.map(\.title) == ["studio.local"])
    }
}
