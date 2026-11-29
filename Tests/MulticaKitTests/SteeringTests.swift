import Foundation
import Testing

@testable import MulticaKit

@Suite("Run steering and read receipts")
struct SteeringTests {
    private func task(
        _ id: String, status: TaskStatus = .running, capability: String? = "task-supplement-v1", canSupplement: Bool? = true,
        trigger: String? = nil
    ) -> AgentTask {
        AgentTask(
            id: id, agentID: "ag", status: status, triggerCommentID: trigger, supplementCapability: capability,
            canSupplement: canSupplement)
    }

    @Test func decodesSupplementFieldsOnTasks() throws {
        let json =
            #"[{"id":"t1","status":"running","supplement_capability":"task-supplement-v1","can_supplement":true},{"id":"t2","status":"running"}]"#
        let tasks = try JSONDecoder.multica.decode([AgentTask].self, from: Data(json.utf8))
        #expect(tasks[0].isSteerable)
        #expect(!tasks[1].isSteerable)
    }

    @Test func onlyRunningTurnsThatTakeInputAreSteerable() {
        #expect(task("a").isSteerable)
        #expect(!task("b", status: .queued).isSteerable)
        #expect(!task("c", capability: nil).isSteerable)
        #expect(!task("d", canSupplement: false).isSteerable)
    }

    @Test func topLevelCommentsJoinRunsNoThreadStarted() {
        let active = [task("assignment"), task("thread-run", trigger: "c1"), task("queued", status: .queued)]
        let targets = RunSteering.defaultTargets(active: active, threadCommentIDs: nil, hasAttachments: false)
        #expect(targets.map(\.id) == ["assignment"])
    }

    @Test func repliesJoinRunsTheirThreadStarted() {
        let active = [task("assignment"), task("this-thread", trigger: "reply-2"), task("other-thread", trigger: "c9")]
        let targets = RunSteering.defaultTargets(
            active: active, threadCommentIDs: ["root", "reply-1", "reply-2"], hasAttachments: false)
        #expect(targets.map(\.id) == ["this-thread"])
    }

    @Test func commentsWithFilesNeverSteer() {
        #expect(RunSteering.defaultTargets(active: [task("a")], threadCommentIDs: nil, hasAttachments: true).isEmpty)
    }

    @Test func decodesReceiptsAndTheLegacySingleReceipt() throws {
        let json = #"""
            [{"type":"comment","id":"c1","created_at":"2026-11-28T09:00:00Z","content":"hi",
              "supplements":[{"task_id":"t1","agent_id":"ag1","status":"delivered","delivered_at":"2026-11-28T09:00:05Z"},
                             {"task_id":"t2","status":"pending"}]},
             {"type":"comment","id":"c2","created_at":"2026-11-28T09:01:00Z","content":"old server",
              "supplement_task_id":"t3","supplement_status":"failed","supplement_failure_reason":"turn_ended"},
             {"type":"comment","id":"c3","created_at":"2026-11-28T09:02:00Z","content":"plain"}]
            """#
        let entries = try JSONDecoder.multica.decode([TimelineEntry].self, from: Data(json.utf8))
        #expect(entries[0].supplements.map(\.status) == [.delivered, .pending])
        #expect(entries[0].supplements[0].agentID == "ag1")
        #expect(entries[0].supplements[0].deliveredAt != nil)
        #expect(entries[0].supplements[1].isInFlight)
        #expect(entries[1].supplements == [CommentSupplementReceipt(taskID: "t3", status: .failed, failureReason: "turn_ended")])
        #expect(entries[2].supplements.isEmpty)
    }

    @Test func receiptLabelsMatchTheWeb() {
        #expect(CommentSupplementReceipt(taskID: "t", status: .pending).label(agentName: "Claude") == "Waiting for Claude to read it")
        #expect(CommentSupplementReceipt(taskID: "t", status: .delivered).label(agentName: "Claude") == "Read by Claude")
        #expect(CommentSupplementReceipt(taskID: "t", status: .failed).label(agentName: "Claude") == "Claude didn't get it")
    }

    @Test func steerTaskIDsAreSentOnlyWhenSet() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let steered = String(decoding: try encoder.encode(CreateCommentRequest(content: "x", steerTaskIDs: ["t1"])), as: UTF8.self)
        #expect(steered.contains(#""steer_task_ids":["t1"]"#))
        let plain = String(decoding: try encoder.encode(CreateCommentRequest(content: "x")), as: UTF8.self)
        #expect(!plain.contains("steer_task_ids"))
    }
}
