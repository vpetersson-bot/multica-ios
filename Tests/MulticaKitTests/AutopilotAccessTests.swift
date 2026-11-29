import Foundation
import Testing

@testable import MulticaKit

private let autopilotJSON = #"""
    {"id":"ap1","workspace_id":"ws-1","title":"Nightly triage","assignee_type":"agent","assignee_id":"ag1","status":"active",
     "execution_mode":"create_issue","created_by_type":"member","created_by_id":"u2","can_write":true,"can_manage_access":true,
     "subscribers":[{"user_type":"member","user_id":"u2","created_at":"2026-11-01T00:00:00Z"}],
     "created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
    """#

private let webhookTriggerJSON = #"""
    {"id":"t2","autopilot_id":"ap1","kind":"webhook","enabled":true,"webhook_path":"/api/webhooks/autopilots/tok",
     "event_filters":[{"event":"pull_request","actions":["opened","synchronize"],
       "conditions":[{"path":"pull_request.base.ref","op":"in","values":["main","release, next"],"ignore_case":true},
                     {"path":"pull_request.draft","op":"equals","value":false}]}],
     "created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}
    """#

private let detailJSON =
    #"{"autopilot":\#(autopilotJSON),"triggers":[\#(webhookTriggerJSON)],"collaborators":[{"user_type":"member","user_id":"u3","granted_by":"u2","created_at":"2026-11-03T00:00:00Z"}]}"#

private func member(_ userID: String, _ role: MemberRole) -> Member {
    Member(id: "m-\(userID)", workspaceID: "ws-1", userID: userID, role: role, name: userID, email: "\(userID)@example.com")
}

@Suite("Autopilot access model")
struct AutopilotAccessModelTests {
    @Test func decodesSubscribersAccessFlagsAndCollaborators() throws {
        let detail = try JSONDecoder.multica.decode(AutopilotDetail.self, from: Data(detailJSON.utf8))
        #expect(detail.autopilot.subscriberIDs == ["u2"])
        #expect(detail.autopilot.canManageAccess == true)
        #expect(detail.autopilot.createdByID == "u2")
        #expect(detail.collaborators?.map(\.userID) == ["u3"])
        #expect(detail.collaborators?.first?.grantedBy == "u2")
    }

    @Test func olderServersOmitTheAccessListAndManageFallsBackToWrite() throws {
        let json = #"{"autopilot":\#(autopilotJSON.replacingOccurrences(of: #""can_manage_access":true,"#, with: "")),"triggers":[]}"#
        let detail = try JSONDecoder.multica.decode(AutopilotDetail.self, from: Data(json.utf8))
        #expect(detail.collaborators == nil)
        #expect(detail.autopilot.canManageAccess == nil)
        #expect(detail.autopilot.canChangeAccess)
    }

    @Test func implicitAccessListsCreatorThenOwnersAndAdmins() throws {
        let autopilot = try JSONDecoder.multica.decode(Autopilot.self, from: Data(autopilotJSON.utf8))
        let members = [member("u1", .owner), member("u2", .admin), member("u3", .member), member("u4", .admin), member("u5", .guest)]
        let entries = AutopilotAccess.implicitEntries(for: autopilot, members: members)
        #expect(entries.map(\.userID) == ["u2", "u1", "u4"])
        #expect(entries.first?.reason == .creator)
        #expect(entries[1].reason == .workspaceAdmin(.owner))

        let collaborators = [AutopilotCollaborator(userID: "u3")]
        let candidates = AutopilotAccess.candidates(for: autopilot, members: members, collaborators: collaborators)
        #expect(candidates.map(\.userID) == ["u5"])
    }

    @Test func writeAndManageRulesMatchTheServer() throws {
        let autopilot = try JSONDecoder.multica.decode(Autopilot.self, from: Data(autopilotJSON.utf8))
        let granted = [AutopilotCollaborator(userID: "u3")]
        #expect(AutopilotAccess.canManage(autopilot, userID: "u2", role: .member))
        #expect(AutopilotAccess.canManage(autopilot, userID: "u9", role: .admin))
        #expect(!AutopilotAccess.canManage(autopilot, userID: "u3", role: .member))
        #expect(AutopilotAccess.canWrite(autopilot, userID: "u3", role: .member, collaborators: granted))
        #expect(!AutopilotAccess.canWrite(autopilot, userID: "u4", role: .member, collaborators: granted))
    }
}

@Suite("Webhook event filters")
struct WebhookEventFilterTests {
    @Test func decodesFiltersWithConditionsAndRoundTripsThem() throws {
        let trigger = try JSONDecoder.multica.decode(AutopilotTrigger.self, from: Data(webhookTriggerJSON.utf8))
        #expect(trigger.eventFilterCount == 1)
        let filter = try #require(trigger.eventFilters.first)
        #expect(filter.actions == ["opened", "synchronize"])
        #expect(filter.conditions[0].op == .isOneOf)
        #expect(filter.conditions[0].values == [.string("main"), .string("release, next")])
        #expect(filter.conditions[0].ignoreCase)
        #expect(filter.conditions[1].value == .bool(false))

        let encoded = try JSONEncoder.multica.encode(filter)
        let json = try #require(String(data: encoded, encoding: .utf8))
        #expect(json.contains(#""ignore_case":true"#))
        #expect(!json.contains(#""values":null"#))
        #expect(try JSONDecoder.multica.decode(WebhookEventFilter.self, from: encoded) == filter)
    }

    @Test func draftsRoundTripStoredFiltersUnchanged() throws {
        let trigger = try JSONDecoder.multica.decode(AutopilotTrigger.self, from: Data(webhookTriggerJSON.utf8))
        let drafts = WebhookEventFilterDraft.drafts(from: trigger.eventFilters)
        #expect(drafts[0].actions == "opened, synchronize")
        // A value holding a comma keeps its quotes inside a list.
        #expect(drafts[0].conditions[0].value == #"main, "release, next""#)
        #expect(drafts[0].conditions[1].value == "false")
        #expect(WebhookEventFilterDraft.resolve(drafts) == trigger.eventFilters)
    }

    @Test func valuesParseAsJSONScalarsOrPlainText() {
        #expect(WebhookFilterText.parse("main") == .string("main"))
        #expect(WebhookFilterText.parse(#""42""#) == .string("42"))
        #expect(WebhookFilterText.parse(" 42 ") == .number(42))
        #expect(WebhookFilterText.parse("-1.5e2") == .number(-150))
        #expect(WebhookFilterText.parse("01") == .string("01"))
        #expect(WebhookFilterText.parse("true") == .bool(true))
        #expect(WebhookFilterText.text(for: .string("42")) == #""42""#)
        #expect(WebhookFilterText.text(for: .string("  padded ")) == #""  padded ""#)
        #expect(WebhookFilterText.text(for: .string("a/b")) == "a/b")
        #expect(WebhookFilterText.text(for: .number(3)) == "3")
        #expect(WebhookFilterText.splitValues(#" main , "fix, docs", ,dev"#) == ["main", #""fix, docs""#, "dev"])
    }

    @Test func incompleteRulesBlockTheSaveInsteadOfBeingDropped() {
        var rule = WebhookEventFilterDraft(event: "  ", actions: "opened,, closed ")
        #expect(rule.eventError == .eventRequired)
        #expect(WebhookEventFilterDraft.resolve([rule]) == nil)
        rule.event = "pull_request"
        rule.conditions = [WebhookConditionDraft(path: "a..b", op: .equals, value: "x")]
        #expect(rule.conditions[0].pathError == .pathInvalid)
        #expect(WebhookEventFilterDraft.resolve([rule]) == nil)
        rule.conditions = [
            WebhookConditionDraft(path: "ref", op: .contains, value: "42"),
            WebhookConditionDraft(path: "sender.login", op: .exists, value: "ignored"),
            WebhookConditionDraft(path: "labels.*.name", op: .isOneOf, value: ""),
        ]
        #expect(rule.conditions[2].valueError == .valueRequired)
        rule.conditions[2].value = "bug, p1"
        let filters = WebhookEventFilterDraft.resolve([rule])
        #expect(filters?.first?.actions == ["opened", "closed"])
        // `contains` takes text: 42 is the text "42".
        #expect(filters?.first?.conditions[0].value == .string("42"))
        #expect(filters?.first?.conditions[1] == WebhookPayloadCondition(path: "sender.login", op: .exists))
        #expect(filters?.first?.conditions[2].values == [.string("bug"), .string("p1")])
    }

    @Test func serverInfoDeclaresPayloadConditionSupport() throws {
        let on = try JSONDecoder.multica.decode(ServerInfo.self, from: Data(#"{"webhook_payload_conditions_supported":true}"#.utf8))
        let off = try JSONDecoder.multica.decode(ServerInfo.self, from: Data("{}".utf8))
        #expect(on.webhookPayloadConditionsSupported)
        #expect(!off.webhookPayloadConditionsSupported)
    }
}

@MainActor
@Suite("Autopilot subscribers and access store")
struct AutopilotAccessStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func makeStore(_ transport: MockTransport) async -> AutopilotDetailStore {
        transport.respond("GET", "/api/autopilots/ap1", json: detailJSON)
        transport.respond("GET", "/api/autopilots/ap1/runs", json: #"{"runs":[],"total":0}"#)
        let store = AutopilotDetailStore(api: APIClient(server: server, transport: transport), autopilotID: "ap1")
        await store.refresh()
        return store
    }

    @Test func refreshLoadsCollaboratorsAndSubscribers() async {
        let store = await makeStore(MockTransport())
        #expect(store.accessListSupported)
        #expect(store.collaborators.map(\.userID) == ["u3"])
        #expect(store.isSubscribed("u2"))
        #expect(store.canManageAccess)
        #expect(store.triggers.first?.eventFilterCount == 1)
    }

    @Test func subscribingSendsTheWholeListAndKeepsTheAnswer() async throws {
        let transport = MockTransport()
        let store = await makeStore(transport)
        transport.respond(
            "PATCH", "/api/autopilots/ap1",
            json: autopilotJSON.replacingOccurrences(
                of: #""subscribers":[{"user_type":"member","user_id":"u2","created_at":"2026-11-01T00:00:00Z"}]"#,
                with: #""subscribers":[{"user_type":"member","user_id":"u2"},{"user_type":"member","user_id":"u1"}]"#))

        await store.addSubscriber("u1")

        let request = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" })
        let body = try #require(request.jsonBody)
        #expect(body.keys.sorted() == ["subscribers"])
        #expect(
            body["subscribers"]
                == .array([
                    .object(["user_type": .string("member"), "user_id": .string("u2")]),
                    .object(["user_type": .string("member"), "user_id": .string("u1")]),
                ]))
        #expect(store.subscriberIDs == ["u2", "u1"])
        // The PATCH answer has no can_manage_access; the detail's value stays.
        #expect(store.autopilot.value?.canManageAccess == true)
    }

    @Test func unsubscribeRevertsWhenRefused() async {
        let transport = MockTransport()
        let store = await makeStore(transport)
        transport.respond("PATCH", "/api/autopilots/ap1", status: 403, json: #"{"error":"only the autopilot creator..."}"#)

        await store.removeSubscriber("u2")

        #expect(store.subscriberIDs == ["u2"])
        #expect(store.mutationError != nil)
    }

    @Test func grantAndRevokeUseTheServerList() async throws {
        let transport = MockTransport()
        let store = await makeStore(transport)
        transport.respond(
            "POST", "/api/autopilots/ap1/collaborators", status: 201,
            json:
                #"{"collaborators":[{"user_type":"member","user_id":"u3","granted_by":"u2","created_at":"2026-11-03T00:00:00Z"},{"user_type":"member","user_id":"u4","granted_by":"u2","created_at":"2026-11-04T00:00:00Z"}]}"#
        )
        await store.grantAccess(to: "u4")
        #expect(store.collaborators.map(\.userID) == ["u3", "u4"])
        let grant = try #require(transport.sentRequests.last { $0.httpMethod == "POST" })
        #expect(grant.jsonBody?["user_id"] == .string("u4"))

        transport.respond("DELETE", "/api/autopilots/ap1/collaborators/u3", status: 500, json: #"{"error":"failed to revoke access"}"#)
        await store.revokeAccess(from: "u3")
        #expect(store.collaborators.map(\.userID) == ["u3", "u4"])
        #expect(store.mutationError != nil)

        transport.respond(
            "DELETE", "/api/autopilots/ap1/collaborators/u3",
            json: #"{"collaborators":[{"user_type":"member","user_id":"u4","granted_by":"u2","created_at":"2026-11-04T00:00:00Z"}]}"#)
        await store.revokeAccess(from: "u3")
        #expect(store.collaborators.map(\.userID) == ["u4"])
    }

    @Test func collaboratorsCannotManageAccess() async {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/autopilots/ap1",
            json: detailJSON.replacingOccurrences(of: #""can_manage_access":true"#, with: #""can_manage_access":false"#))
        transport.respond("GET", "/api/autopilots/ap1/runs", json: #"{"runs":[],"total":0}"#)
        let store = AutopilotDetailStore(api: APIClient(server: server, transport: transport), autopilotID: "ap1")
        await store.refresh()

        await store.grantAccess(to: "u4")

        #expect(store.canWrite)
        #expect(!store.canManageAccess)
        #expect(!transport.sentRequests.contains { $0.httpMethod == "POST" })
    }

    @Test func savingEventFiltersSendsThemWholeAndClearingSendsAnEmptyList() async throws {
        let transport = MockTransport()
        let store = await makeStore(transport)
        transport.respond("PATCH", "/api/autopilots/ap1/triggers/t2", json: webhookTriggerJSON)
        let trigger = try #require(store.triggers.first)

        await store.updateTrigger(trigger, schedule: nil, label: nil, eventFilters: [WebhookEventFilter(event: "push")])
        var body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["event_filters"] == .array([.object(["event": .string("push")])]))
        #expect(body["label"] == nil)

        await store.updateTrigger(trigger, schedule: nil, label: "Renamed")
        body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["event_filters"] == nil)

        await store.updateTrigger(trigger, schedule: nil, label: nil, eventFilters: [])
        body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["event_filters"] == .array([]))
    }
}

private let deliveriesJSON = #"""
    {"deliveries":[
     {"id":"d1","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"github","event":"github.pull_request.opened",
      "dedupe_key":"abc","dedupe_source":"x-github-delivery","signature_status":"valid","status":"dispatched","attempt_count":1,
      "dispatch_attempts":1,"available_at":"2026-11-27T10:00:00Z","content_type":"application/json","response_status":202,
      "autopilot_run_id":"r1","replayed_from_delivery_id":null,"error":null,"reason_code":null,"replay_idempotency_key":null,
      "received_at":"2026-11-27T10:00:00Z","last_attempt_at":"2026-11-27T10:00:01Z","created_at":"2026-11-27T10:00:00Z"},
     {"id":"d2","workspace_id":"ws-1","autopilot_id":"ap1","trigger_id":"t2","provider":"generic","event":"push",
      "signature_status":"not_required","status":"ignored","attempt_count":1,"dispatch_attempts":0,"available_at":"",
      "response_status":null,"error":null,"reason_code":"payload_filtered",
      "payload_condition_failure":{"filter_index":0,"condition_index":1,"condition":{"path":"ref","op":"equals","value":"refs/heads/main"},
        "actual_values":["refs/heads/dev"],"missing":false,"truncated":false},
      "received_at":"2026-11-28T10:00:00Z","last_attempt_at":"2026-11-28T10:00:00Z","created_at":"2026-11-28T10:00:00Z"},
     {"id":"d3","status":"some_new_status","received_at":"2026-11-26T10:00:00Z","signature_status":"invalid"},
     {"status":"broken row without an id"}],"total":4}
    """#

@MainActor
@Suite("Webhook deliveries store")
struct WebhookDeliveriesStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func makeStore(_ transport: MockTransport) -> WebhookDeliveriesStore {
        transport.respond("GET", "/api/autopilots/ap1/deliveries", json: deliveriesJSON)
        return WebhookDeliveriesStore(api: APIClient(server: server, transport: transport), autopilotID: "ap1")
    }

    @Test func listsNewestFirstAndSkipsUnreadableRows() async {
        let store = makeStore(MockTransport())
        await store.refresh()
        #expect(store.deliveries.map(\.id) == ["d2", "d1", "d3"])
        #expect(store.deliveries[0].ignoreReasonCode == "payload_filtered")
        #expect(store.deliveries[0].payloadConditionFailure?.actualValues == ["refs/heads/dev"])
        #expect(store.deliveries[0].availableAt == nil)
        #expect(store.deliveries[1].responseStatus == 202)
        #expect(store.deliveries[2].status.rawValue == "some_new_status")
        #expect(store.deliveries[2].replayBlocker == .invalidSignature)
        #expect(store.deliveries[1].replayBlocker == nil)
    }

    @Test func detailCarriesBodiesAndPrettyHeaders() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond(
            "GET", "/api/autopilots/ap1/deliveries/d1",
            json:
                #"{"id":"d1","autopilot_id":"ap1","status":"dispatched","signature_status":"valid","raw_body":"{\"action\":\"opened\"}","selected_headers":{"X-GitHub-Event":"pull_request","Content-Type":"application/json"},"response_body":"accepted","received_at":"2026-11-27T10:00:00Z"}"#
        )

        let detail = try #require(await store.loadDetail("d1"))

        #expect(detail.rawBody == #"{"action":"opened"}"#)
        #expect(detail.responseBody == "accepted")
        let headers = try #require(detail.selectedHeaders)
        #expect(headers.contains(#""X-GitHub-Event" : "pull_request""#))
        #expect(store.delivery("d1")?.hasDetail == true)
    }

    @Test func replaySendsAnIdempotencyKeyAndAddsTheNewDelivery() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond(
            "POST", "/api/autopilots/ap1/deliveries/d1/replay", status: 202,
            json:
                #"{"id":"d9","autopilot_id":"ap1","status":"queued","signature_status":"not_required","replayed_from_delivery_id":"d1","raw_body":"{}","received_at":"2026-11-28T12:00:00Z"}"#
        )

        let ok = await store.replay(try #require(store.delivery("d1")))

        #expect(ok)
        let request = try #require(transport.sentRequests.last { $0.httpMethod == "POST" })
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key")?.isEmpty == false)
        #expect(store.deliveries.first?.id == "d9")
        #expect(store.deliveries.first?.replayBlocker == .queued)
        #expect(store.total == 5)
        #expect(store.replaying.isEmpty)
    }

    @Test func replayIsRefusedLocallyForInvalidSignaturesAndReportsServerErrors() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()

        #expect(!(await store.replay(try #require(store.delivery("d3")))))
        #expect(!transport.sentRequests.contains { $0.httpMethod == "POST" })

        transport.respond(
            "POST", "/api/autopilots/ap1/deliveries/d2/replay", status: 400, json: #"{"error":"autopilot is not active"}"#)
        #expect(!(await store.replay(try #require(store.delivery("d2")))))
        #expect(store.mutationError == "autopilot is not active")
    }

    @Test func runEventsForThisAutopilotRefreshTheList() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.apply(RealtimeEvent(type: "autopilot:run_start", payload: .strings(["autopilot_id": "other"])))
        #expect(!store.isLoaded)
        await store.apply(RealtimeEvent(type: "autopilot:run_start", payload: .strings(["autopilot_id": "ap1"])))
        #expect(store.isLoaded)
    }
}
