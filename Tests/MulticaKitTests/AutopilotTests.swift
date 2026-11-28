import Foundation
import Testing

@testable import MulticaKit

private let autopilotJSON = #"""
    {"id":"ap1","workspace_id":"ws-1","title":"Nightly triage","description":"Triage new bugs","project_id":null,
     "assignee_type":"agent","assignee_id":"ag1","status":"active","execution_mode":"create_issue",
     "issue_title_template":"Triage {{date}}","created_by_type":"member","created_by_id":"u1","last_run_at":null,
     "can_write":true,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
    """#

private let scheduleTriggerJSON = #"""
    {"id":"t1","autopilot_id":"ap1","kind":"schedule","enabled":true,"cron_expression":"TZ=Europe/Stockholm 0 9 * * 1-5",
     "timezone":"Europe/Stockholm","next_run_at":"2026-12-01T08:00:00Z","webhook_token":null,"label":"Weekdays",
     "last_fired_at":null,"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z"}
    """#

private let webhookTriggerJSON = #"""
    {"id":"t2","autopilot_id":"ap1","kind":"webhook","enabled":true,"cron_expression":null,"timezone":null,"next_run_at":null,
     "webhook_token":"tok","webhook_path":"/api/webhooks/autopilots/tok","label":null,"event_filters":[{"event":"push"}],
     "last_fired_at":null,"created_at":"2026-11-02T00:00:00Z","updated_at":"2026-11-02T00:00:00Z"}
    """#

private let runsJSON = #"""
    {"runs":[
     {"id":"r1","autopilot_id":"ap1","trigger_id":"t1","source":"schedule","status":"issue_created","issue_id":"i1","task_id":null,
      "triggered_at":"2026-11-27T08:00:00Z","completed_at":null,"failure_reason":null,"created_at":"2026-11-27T08:00:00Z"},
     {"id":"r2","autopilot_id":"ap1","trigger_id":null,"source":"manual","status":"skipped","issue_id":null,"task_id":null,
      "triggered_at":"2026-11-28T08:00:00Z","completed_at":"2026-11-28T08:00:01Z","failure_reason":"Runtime offline",
      "reason_code":"runtime_offline","created_at":"2026-11-28T08:00:00Z"}],"total":2}
    """#

@Suite("Autopilot models")
struct AutopilotModelTests {
    @Test func detailDecodesAutopilotAndTriggers() throws {
        let json = #"{"autopilot":\#(autopilotJSON),"triggers":[\#(scheduleTriggerJSON),\#(webhookTriggerJSON)],"collaborators":[]}"#
        let detail = try JSONDecoder.multica.decode(AutopilotDetail.self, from: Data(json.utf8))
        #expect(detail.autopilot.executionMode == .createIssue)
        #expect(detail.autopilot.issueTitleTemplate == "Triage {{date}}")
        #expect(detail.autopilot.isWritable)
        #expect(detail.triggers.count == 2)
        #expect(detail.triggers[0].schedule?.repeats == .weekly)
        #expect(detail.triggers[0].schedule?.timezone == "Europe/Stockholm")
        #expect(detail.triggers[1].eventFilterCount == 1)
    }

    @Test func webhookAddressResolvesAgainstSelfHostedServer() throws {
        let trigger = try JSONDecoder.multica.decode(AutopilotTrigger.self, from: Data(webhookTriggerJSON.utf8))
        let server = ServerConfiguration(apiURL: URL(string: "http://192.168.1.20:8080")!)
        #expect(trigger.webhookAddress(on: server)?.absoluteString == "http://192.168.1.20:8080/api/webhooks/autopilots/tok")

        var published = trigger
        published.webhookURL = "https://multica.example.com/api/webhooks/autopilots/tok"
        #expect(published.webhookAddress(on: server)?.host() == "multica.example.com")

        let legacy = try JSONDecoder.multica.decode(
            AutopilotTrigger.self, from: Data(#"{"id":"t3","kind":"webhook","webhook_token":"abc"}"#.utf8))
        #expect(legacy.webhookPath == "/api/webhooks/autopilots/abc")
    }

    @Test func runsDecodeStatusesAndReasons() throws {
        let list = try JSONDecoder.multica.decode(AutopilotRunList.self, from: Data(runsJSON.utf8))
        #expect(list.runs.map(\.status) == [.issueCreated, .skipped])
        #expect(list.runs[1].failureReason == "Runtime offline")
        #expect(list.runs[1].reasonCode == "runtime_offline")
        #expect(list.runs[1].status.isFinished)
        #expect(!list.runs[0].status.isFinished)
    }

    @Test func olderAutopilotPayloadTreatsMissingCanWriteAsAllowed() throws {
        let json = #"{"id":"a","title":"Old","assignee_id":"ag1","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}"#
        let autopilot = try JSONDecoder.multica.decode(Autopilot.self, from: Data(json.utf8))
        #expect(autopilot.canWrite == nil)
        #expect(autopilot.isWritable)
        #expect(autopilot.executionMode == .createIssue)
    }
}

@Suite("Autopilot schedule")
struct AutopilotScheduleTests {
    @Test func structuredSchedulesProduceCron() {
        var schedule = AutopilotSchedule(hour: 9, minute: 30, timezone: "UTC")
        #expect(schedule.cronFields == "30 9 * * *")
        #expect(schedule.cronExpression == "TZ=UTC 30 9 * * *")

        schedule.repeats = .weekly
        schedule.weekdays = [1, 2, 3, 4, 5]
        #expect(schedule.cronFields == "30 9 * * 1-5")
        schedule.weekdays = [0, 1, 2, 4]
        #expect(schedule.cronFields == "30 9 * * 0-2,4")

        schedule.repeats = .monthly
        schedule.dayOfMonth = 15
        #expect(schedule.cronFields == "30 9 15 * *")

        schedule.repeats = .hourly
        schedule.interval = 1
        #expect(schedule.cronFields == "30 * * * *")
        schedule.interval = 4
        #expect(schedule.cronFields == "30 */4 * * *")

        schedule.repeats = .minutes
        schedule.interval = 15
        #expect(schedule.cronFields == "*/15 * * * *")
    }

    @Test(arguments: [
        "0 9 * * *", "15 8 * * 1-5", "0 18 * * 0,6", "0 9 1 * *", "5 * * * *", "0 */6 * * *", "*/10 * * * *", "* * * * *",
    ])
    func structuredCronRoundTrips(_ cron: String) {
        let schedule = AutopilotSchedule(cron: cron, timezone: "UTC")
        #expect(schedule.repeats != .custom)
        #expect(schedule.cronFields == cron)
    }

    @Test func zonePrefixWinsOverColumnAndIsStripped() {
        let schedule = AutopilotSchedule(cron: "TZ=Asia/Tokyo 0 7 * * 1", timezone: "UTC")
        #expect(schedule.timezone == "Asia/Tokyo")
        #expect(schedule.repeats == .weekly)
        #expect(schedule.weekdays == [1])
        #expect(schedule.cronExpression == "TZ=Asia/Tokyo 0 7 * * 1")
    }

    @Test(arguments: ["0 9 * 1 *", "0 9-17 * * *", "0 9 1 * 1", "@daily", "0 9 L * *"])
    func unsupportedCronStaysCustomVerbatim(_ cron: String) {
        let schedule = AutopilotSchedule(cron: cron, timezone: "UTC")
        #expect(schedule.repeats == .custom)
        #expect(schedule.cronFields == cron)
        #expect(schedule.isValid)
    }

    @Test func sundayAsSevenParsesAsZero() {
        #expect(AutopilotSchedule.parseDays("7") == [0])
        #expect(AutopilotSchedule.parseDays("5-7") == [5, 6, 0])
        #expect(AutopilotSchedule.parseDays("x") == nil)
    }

    @Test func validation() {
        var schedule = AutopilotSchedule(repeats: .weekly, weekdays: [])
        #expect(!schedule.isValid)
        schedule.weekdays = [3]
        #expect(schedule.isValid)
        schedule.repeats = .custom
        schedule.customCron = "0 9 *"
        #expect(!schedule.isValid)
    }

    @Test func summaryCollapsesWeekdayRuns() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        let weekdays = AutopilotSchedule(repeats: .weekly, hour: 9, minute: 0, weekdays: [1, 2, 3, 4, 5])
        #expect(weekdays.summary(calendar: calendar) == "Mon–Fri at 09:00")
        let pair = AutopilotSchedule(repeats: .weekly, hour: 18, minute: 5, weekdays: [0, 6])
        #expect(pair.summary(calendar: calendar) == "Sun, Sat at 18:05")
        #expect(AutopilotSchedule(repeats: .hourly, minute: 15, interval: 2).summary() == "Every 2 hours at :15")
    }
}

@MainActor
@Suite("Autopilot detail store")
struct AutopilotDetailStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private func makeStore(_ transport: MockTransport, onChange: @escaping @MainActor (Autopilot?) -> Void = { _ in })
        -> AutopilotDetailStore
    {
        transport.respond(
            "GET", "/api/autopilots/ap1", json: #"{"autopilot":\#(autopilotJSON),"triggers":[\#(scheduleTriggerJSON)]}"#)
        transport.respond("GET", "/api/autopilots/ap1/runs", json: runsJSON)
        return AutopilotDetailStore(api: APIClient(server: server, transport: transport), autopilotID: "ap1", onChange: onChange)
    }

    @Test func refreshLoadsTriggersRunsNewestFirstAndDerivesKinds() async {
        let store = makeStore(MockTransport())
        await store.refresh()
        #expect(store.autopilot.value?.title == "Nightly triage")
        #expect(store.triggers.map(\.id) == ["t1"])
        #expect(store.runs.map(\.id) == ["r2", "r1"])
        #expect(store.autopilot.value?.triggerKinds == ["schedule"])
        #expect(store.canRunNow)
    }

    @Test func runNowSendsIdempotencyKeyAndReportsSkippedRun() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond(
            "POST", "/api/autopilots/ap1/trigger",
            json:
                #"{"id":"r3","autopilot_id":"ap1","source":"manual","status":"skipped","failure_reason":"Agent runtime is offline","triggered_at":"2026-11-28T09:00:00Z"}"#
        )

        await store.runNow()

        let request = try #require(transport.sentRequests.last { $0.url?.path == "/api/autopilots/ap1/trigger" })
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key")?.isEmpty == false)
        #expect(store.mutationError == "Agent runtime is offline")
        #expect(store.lastManualRun?.status == .skipped)
        #expect(!store.isRunning)
    }

    @Test func runNowIsUnavailableWhenPausedOrReadOnly() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        transport.respond(
            "GET", "/api/autopilots/ap1",
            json:
                #"{"autopilot":\#(autopilotJSON.replacingOccurrences(of: #""can_write":true"#, with: #""can_write":false"#)),"triggers":[]}"#
        )
        await store.refresh()
        #expect(!store.canWrite)
        #expect(!store.canRunNow)
    }

    @Test func triggerToggleRollsBackWhenRefused() async {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond("PATCH", "/api/autopilots/ap1/triggers/t1", status: 403, json: #"{"error":"not allowed"}"#)

        await store.setTriggerEnabled(false, store.triggers[0])

        #expect(store.triggers[0].enabled)
        #expect(store.mutationError == "not allowed")
    }

    @Test func addScheduleSendsCronWithZoneAndTimezone() async throws {
        let transport = MockTransport()
        let store = makeStore(transport)
        await store.refresh()
        transport.respond(
            "POST", "/api/autopilots/ap1/triggers", json: scheduleTriggerJSON.replacingOccurrences(of: #""t1""#, with: #""t9""#))

        let ok = await store.addSchedule(AutopilotSchedule(hour: 7, minute: 0, timezone: "Europe/Stockholm"), label: "  ")

        #expect(ok)
        let body = try #require(transport.sentRequests.last { $0.httpMethod == "POST" }?.jsonBody)
        #expect(body["kind"] == .string("schedule"))
        #expect(body["cron_expression"] == .string("TZ=Europe/Stockholm 0 7 * * *"))
        #expect(body["timezone"] == .string("Europe/Stockholm"))
        #expect(body["label"] == nil)
        #expect(store.triggers.map(\.id) == ["t1", "t9"])
    }

    @Test func saveSendsAssigneeTypeWithIdAndClearsProject() async throws {
        let transport = MockTransport()
        var changed: Autopilot?
        let store = makeStore(transport) { changed = $0 }
        await store.refresh()
        transport.respond("PATCH", "/api/autopilots/ap1", json: autopilotJSON)

        var draft = AutopilotDraft(store.autopilot.value!)
        draft.assignee = ActorRef(type: .squad, id: "sq1")
        draft.executionMode = .runOnly
        await store.save(draft)

        let body = try #require(transport.sentRequests.last { $0.httpMethod == "PATCH" }?.jsonBody)
        #expect(body["assignee_type"] == .string("squad"))
        #expect(body["assignee_id"] == .string("sq1"))
        #expect(body["execution_mode"] == .string("run_only"))
        #expect(body["project_id"] == .null)
        #expect(changed?.id == "ap1")
    }

    @Test func deletedEventMarksPageDeleted() async {
        let store = makeStore(MockTransport())
        await store.refresh()
        await store.apply(RealtimeEvent(type: "autopilot:deleted", payload: .object(["autopilot_id": .string("other")])))
        #expect(!store.isDeleted)
        await store.apply(RealtimeEvent(type: "autopilot:deleted", payload: .object(["autopilot_id": .string("ap1")])))
        #expect(store.isDeleted)
    }

    @Test func listCreateAndDetailChangesUpdateRows() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/autopilots", json: #"{"autopilots":[\#(autopilotJSON)],"total":1}"#)
        transport.respond("POST", "/api/autopilots", json: autopilotJSON.replacingOccurrences(of: #""ap1""#, with: #""ap2""#))
        let list = AutopilotsStore(api: APIClient(server: server, transport: transport))
        await list.refresh()

        let created = await list.create(AutopilotDraft(title: "New", assignee: ActorRef(type: .agent, id: "ag1")))
        #expect(created?.id == "ap2")
        #expect(list.visibleAutopilots.count == 2)

        list.detailChanged(id: "ap1", to: nil)
        #expect(list.visibleAutopilots.map(\.id) == ["ap2"])
    }
}
