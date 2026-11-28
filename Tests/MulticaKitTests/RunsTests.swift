import Foundation
import Testing

@testable import MulticaKit

@Suite("Agent runs and transcripts")
struct RunsDecodingTests {
    @Test func agentTaskDecodesLenientlyAndKeepsUnknownStatuses() throws {
        let json = #"""
            [{"id":"t1","agent_id":"ag1","issue_id":"i1","status":"running","priority":2,"started_at":"2026-11-28T09:00:00.123Z","created_at":"2026-11-28T08:59:00Z","trigger_summary":"Please **fix** the [login](https://x.test) bug","usage":[{"model":"m"}],"attempt":"bad"},
             {"id":"t2","status":"paused_by_admin"},
             {"id":"t3"}]
            """#
        let tasks = try JSONDecoder.multica.decode([AgentTask].self, from: Data(json.utf8))
        #expect(tasks.count == 3)
        #expect(tasks[0].status == .running)
        #expect(tasks[0].status.isActive)
        #expect(tasks[0].attempt == nil)
        #expect(tasks[0].startDate == tasks[0].startedAt)
        #expect(tasks[0].triggerDescription == "Please fix the login bug")
        #expect(tasks[1].status.rawValue == "paused_by_admin")
        #expect(!tasks[1].status.isActive && !tasks[1].status.isTerminal)
        #expect(tasks[2].status == .cancelled)
        #expect(tasks[2].triggerDescription == "Initial run")
    }

    @Test func triggerDescriptionsFollowTheWebLabels() {
        #expect(AgentTask(id: "a", agentID: "x", status: .queued, autopilotRunID: "r").triggerDescription == "Autopilot run")
        #expect(AgentTask(id: "a", agentID: "x", status: .queued, triggerCommentID: "c").triggerDescription == "Comment trigger")
        #expect(AgentTask(id: "a", agentID: "x", status: .queued, parentTaskID: "p").triggerDescription == "Retry")
        #expect(AgentTask(id: "a", agentID: "x", status: .queued, parentTaskID: "p", attempt: 3).triggerDescription == "Retry 3")
    }

    @Test func taskMessagesDegradePerField() throws {
        let json = #"""
            [{"task_id":"t1","seq":3,"type":"tool_use","tool":"Bash","call_id":"c1","input":{"command":"swift test\n--parallel","timeout":30}},
             {"task_id":"t1","seq":4,"type":"brand_new","content":"hello","output_truncated":"yes"},
             {"seq":5,"type":"tool_result","output":"ok","output_truncated":true,"details_hidden":true}]
            """#
        let messages = try JSONDecoder.multica.decode([TaskMessage].self, from: Data(json.utf8))
        #expect(messages.count == 3)
        #expect(messages[0].inputSummary == "swift test")
        #expect(messages[0].inputJSON?.contains("\"timeout\" : 30") == true)
        #expect(messages[1].type.rawValue == "brand_new")
        #expect(messages[1].outputTruncated == nil)
        #expect(messages[2].taskID == "")
        #expect(messages[2].outputTruncated == true)
        #expect(messages[2].detailsHidden)
    }

    @Test func cancelResponseCarriesTheWithdrawnChatMessage() throws {
        let json = #"""
            {"id":"t1","status":"cancelled","cancelled_chat_message":{"chat_session_id":"s1","message_id":"m1","content":"draft","restore_to_input":true}}
            """#
        let response = try JSONDecoder.multica.decode(CancelTaskResponse.self, from: Data(json.utf8))
        #expect(response.task?.status == .cancelled)
        #expect(response.cancelledChatMessage?.restoreToInput == true)
        #expect(response.cancelledChatMessage?.content == "draft")

        let bare = try JSONDecoder.multica.decode(CancelTaskResponse.self, from: Data("{}".utf8))
        #expect(bare.task == nil)
        #expect(bare.cancelledChatMessage == nil)
    }
}

@Suite("Transcript steps")
struct TranscriptStepTests {
    private func message(_ seq: Int, _ type: TaskMessageType, tool: String? = nil, callID: String? = nil, content: String? = nil)
        -> TaskMessage
    {
        TaskMessage(taskID: "t1", seq: seq, type: type, callID: callID, tool: tool, content: content, output: content)
    }

    @Test func adjacentFragmentsMergeAndToolCallsPairByCallID() {
        let steps = TranscriptStep.build([
            message(1, .thinking, content: "Let me "),
            message(2, .thinking, content: "look."),
            message(3, .text, content: "Running "),
            message(4, .text, content: "tests."),
            message(5, .toolUse, tool: "Bash", callID: "a"),
            message(6, .toolUse, tool: "Bash", callID: "b"),
            // Results can complete out of order; the call ID decides.
            message(7, .toolResult, tool: "Bash", callID: "b", content: "B done"),
            message(8, .toolResult, tool: "Bash", callID: "a", content: "A done"),
            message(9, .error, content: "boom"),
        ])
        #expect(steps.count == 5)
        #expect(steps[0] == .thinking(seq: 1, content: "Let me look."))
        #expect(steps[1] == .text(seq: 3, content: "Running tests."))
        guard case .toolCall(5, "Bash", let callA?, let resultA?) = steps[2],
            case .toolCall(6, "Bash", _, let resultB?) = steps[3]
        else {
            Issue.record("tool calls did not pair: \(steps)")
            return
        }
        #expect(callA.callID == "a")
        #expect(resultA.output == "A done")
        #expect(resultB.output == "B done")
        #expect(steps[4] == .error(seq: 9, content: "boom"))
    }

    @Test func rowsWithoutCallIDsPairFirstInFirstOutByToolAndOrphansStandAlone() {
        let steps = TranscriptStep.build([
            message(4, .toolResult, tool: "Read", content: "second"),
            message(1, .toolUse, tool: "Read"),
            message(2, .toolUse, tool: "Read"),
            message(3, .toolResult, tool: "Read", content: "first"),
            message(5, .toolResult, tool: "Grep", content: "orphan"),
        ])
        #expect(steps.count == 3)
        if case .toolCall(1, _, _, let result?) = steps[0] { #expect(result.output == "first") } else { Issue.record("\(steps[0])") }
        if case .toolCall(2, _, _, let result?) = steps[1] { #expect(result.output == "second") } else { Issue.record("\(steps[1])") }
        if case .toolCall(5, "Grep", nil, let result?) = steps[2] {
            #expect(result.output == "orphan")
        } else {
            Issue.record("\(steps[2])")
        }
    }

    @Test func mergeIsIdempotentBySeqAndPrefersVisibleDetails() {
        var hidden = message(2, .toolUse, tool: "Bash")
        hidden.detailsHidden = true
        let merged = TranscriptStep.merge(
            [message(1, .text, content: "a"), hidden], with: [message(2, .toolUse, tool: "Bash"), message(1, .text, content: "dup")])
        #expect(merged.map(\.seq) == [1, 2])
        #expect(merged[0].content == "a")
        #expect(merged[1].detailsHidden == false)
    }
}

@MainActor
@Suite("Run stores")
struct RunStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    private static let runs = #"""
        [{"id":"done-old","agent_id":"ag1","issue_id":"i1","status":"completed","created_at":"2026-11-27T08:00:00Z","completed_at":"2026-11-27T09:00:00Z"},
         {"id":"queued","agent_id":"ag1","issue_id":"i1","status":"queued","created_at":"2026-11-28T08:00:00Z"},
         {"id":"running","agent_id":"ag1","issue_id":"i1","status":"running","created_at":"2026-11-28T09:00:00Z"},
         {"id":"failed-new","agent_id":"ag1","issue_id":"i1","status":"failed","created_at":"2026-11-28T07:00:00Z","completed_at":"2026-11-28T07:30:00Z"},
         {"id":"cancelled-new","agent_id":"ag1","issue_id":"i1","status":"cancelled","created_at":"2026-11-28T07:00:00Z","completed_at":"2026-11-28T07:30:00Z"}]
        """#

    @Test func issueRunsSplitActiveFromPastAndCancelUsesTheIssueRoute() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/issues/i1/task-runs", json: Self.runs)
        transport.respond("POST", "/api/issues/i1/tasks/running/cancel", json: #"{"id":"running","issue_id":"i1","status":"cancelled"}"#)
        let store = IssueRunsStore(api: APIClient(server: server, transport: transport), issueID: "i1")

        await store.refresh()
        #expect(store.activeRuns.map(\.id) == ["running", "queued"])
        #expect(store.pastRuns.map(\.id) == ["failed-new", "cancelled-new", "done-old"])

        await store.cancel(try #require(store.activeRuns.first))
        #expect(store.activeRuns.map(\.id) == ["queued"])
        #expect(store.mutationError == nil)
    }

    @Test func issueRunsRefetchOnlyForTheirOwnLifecycleEvents() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/issues/i1/task-runs", json: Self.runs)
        let store = IssueRunsStore(api: APIClient(server: server, transport: transport), issueID: "i1")
        await store.refresh()
        #expect(transport.sentRequests.count == 1)

        await store.apply(RealtimeEvent(type: "task:completed", payload: .strings(["task_id": "x", "issue_id": "other"])))
        await store.apply(RealtimeEvent(type: "task:message", payload: .strings(["task_id": "running", "issue_id": "i1"])))
        #expect(transport.sentRequests.count == 1)

        await store.apply(RealtimeEvent(type: "task:dispatch", payload: .strings(["task_id": "new", "issue_id": "i1"])))
        // Chat-sourced events about a run already listed still count.
        await store.apply(RealtimeEvent(type: "task:cancelled", payload: .strings(["task_id": "queued"])))
        #expect(transport.sentRequests.count == 3)
    }

    @Test func transcriptStreamsMessagesAndFollowsStatus() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/tasks/t1/messages", json: #"[{"task_id":"t1","seq":1,"type":"text","content":"Hi"}]"#)
        transport.respond("POST", "/api/tasks/t1/cancel", json: #"{"id":"t1","status":"cancelled"}"#)
        let store = RunTranscriptStore(
            api: APIClient(server: server, transport: transport), task: AgentTask(id: "t1", agentID: "ag1", status: .dispatched))
        await store.refresh()
        #expect(store.steps == [.text(seq: 1, content: "Hi")])

        let frame = #"{"task_id":"t1","seq":2,"type":"text","content":" there"}"#
        await store.apply(
            RealtimeEvent(type: "task:message", payload: .strings(["task_id": "t1"]), payloadData: Data(frame.utf8)))
        await store.apply(
            RealtimeEvent(type: "task:message", payload: .strings(["task_id": "other"]), payloadData: Data(frame.utf8)))
        #expect(store.steps == [.text(seq: 1, content: "Hi there")])
        #expect(store.task.status == .running)
        #expect(store.isLive)

        // No issue: a chat turn cancels through the task route.
        await store.cancel()
        #expect(store.task.status == .cancelled)
        #expect(!store.isLive)
        #expect(transport.sentRequests.last?.url?.path == "/api/tasks/t1/cancel")
    }

    @Test func transcriptTakesTheTerminalStatusAndRefetches() async {
        let transport = MockTransport()
        transport.respond("GET", "/api/tasks/t1/messages", json: "[]")
        let store = RunTranscriptStore(
            api: APIClient(server: server, transport: transport),
            task: AgentTask(id: "t1", agentID: "ag1", issueID: "i1", status: .running))
        await store.refresh()
        await store.apply(
            RealtimeEvent(type: "task:failed", payload: .strings(["task_id": "t1", "status": "failed", "failure_reason": "timeout"])))
        #expect(store.task.status == .failed)
        #expect(store.task.failureReason == "timeout")
        #expect(transport.sentRequests.count == 2)
    }
}

extension JSONValue {
    /// A flat object of string values, the shape of most realtime payloads.
    static func strings(_ values: [String: String]) -> JSONValue {
        .object(values.mapValues(JSONValue.string))
    }
}
