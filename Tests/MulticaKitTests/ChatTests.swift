import Foundation
import Testing

@testable import MulticaKit

@Suite("Chat payloads")
struct ChatDecodingTests {
    @Test func pendingTaskDecodesQueueAndDropsMalformedRows() throws {
        let json = #"""
            {"task_id":"t1","status":"running","supports_queue":true,"can_supplement":false,
             "queued_tasks":[{"task_id":"q1","content":"next","created_at":"2026-11-28T09:00:00Z"},{"content":"no id"}]}
            """#
        let pending = try JSONDecoder.multica.decode(ChatPendingTask.self, from: Data(json.utf8))
        #expect(pending.isWorking)
        #expect(pending.status == .running)
        #expect(pending.supportsQueue)
        #expect(pending.canSupplement == false)
        #expect(pending.queuedTasks.map(\.taskID) == ["q1"])
        #expect(pending.queuedTasks.first?.status == .queued)

        let idle = try JSONDecoder.multica.decode(ChatPendingTask.self, from: Data(#"{"task_id":""}"#.utf8))
        #expect(!idle.isWorking)
        #expect(idle.canSupplement == nil)
    }

    @Test func messagesKeepQuickActionsAndSurviveMalformedOnes() throws {
        let good = #"""
            {"id":"m1","chat_session_id":"s1","role":"assistant","content":"Done","created_at":"2026-11-28T09:00:00Z",
             "quick_actions":[{"label":"Open PR","prompt":"Open a pull request","primary":true},{"label":"Tests","prompt":"Run tests"}]}
            """#
        let message = try JSONDecoder.multica.decode(ChatMessage.self, from: Data(good.utf8))
        #expect(message.quickActions.map(\.label) == ["Open PR", "Tests"])
        #expect(message.quickActions[0].primary)
        #expect(!message.quickActions[1].primary)

        let bad = #"{"id":"m1","role":"assistant","content":"Done","created_at":"2026-11-28T09:00:00Z","quick_actions":[{"label":1}]}"#
        #expect(try JSONDecoder.multica.decode(ChatMessage.self, from: Data(bad.utf8)).quickActions.isEmpty)
    }

    @Test func attachmentsPreferTheDurableMarkdownURL() {
        #expect(Attachment(id: "a1", filename: "f", url: "https://s3/x", markdownURL: "https://api/x").markdownLink == "https://api/x")
        #expect(Attachment(id: "a1", filename: "f", url: "https://s3/x").markdownLink == "/api/attachments/a1/download")
    }
}

@MainActor
@Suite("Chat stores")
struct ChatStoreTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)
    let chat = ChatSession(
        id: "s1", workspaceID: "ws", agentID: "ag1", title: "Plan", createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0))

    private static let reply = #"""
        [{"id":"m1","chat_session_id":"s1","role":"user","content":"Hi","created_at":"2026-11-28T08:00:00Z"},
         {"id":"m2","chat_session_id":"s1","role":"assistant","content":"Hello","created_at":"2026-11-28T08:01:00Z",
          "quick_actions":[{"label":"Next","prompt":"Do the next step"}]}]
        """#

    private func transport(pending: String = "{}") -> MockTransport {
        let transport = MockTransport()
        transport.respond("GET", "/api/chat/sessions/s1/messages", json: Self.reply)
        transport.respond("GET", "/api/chat/sessions/s1/pending-task", json: pending)
        transport.respond("POST", "/api/chat/sessions/s1/read", json: "{}")
        return transport
    }

    @Test func idleConversationOffersTheLatestReplysQuickActions() async {
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport()), session: chat)
        await store.refresh()
        #expect(!store.isAgentWorking)
        #expect(store.quickActions.map(\.prompt) == ["Do the next step"])
    }

    @Test func runningTurnHidesSuggestionsAndAllowsSteeringOnlyWhenTheServerSupportsIt() async {
        let running = #"{"task_id":"t1","status":"running","supports_queue":true,"can_supplement":true}"#
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport(pending: running)), session: chat)
        await store.refresh()
        #expect(store.isAgentWorking)
        #expect(store.quickActions.isEmpty)
        #expect(store.canSendWhileWorking)
        #expect(store.willSteer)

        let legacy = ChatConversationStore(
            api: APIClient(server: server, transport: transport(pending: #"{"task_id":"t1","status":"running"}"#)), session: chat)
        await legacy.refresh()
        #expect(!legacy.canSendWhileWorking)
        #expect(await legacy.send("more") == false)
    }

    @Test func sendAfterRunQueuesInsteadOfSteering() async throws {
        let running = #"{"task_id":"t1","status":"running","supports_queue":true,"can_supplement":true}"#
        let transport = transport(pending: running)
        transport.respond(
            "POST", "/api/chat/sessions/s1/messages",
            json: #"{"message_id":"m3","task_id":"t2","queued":true,"supports_queue":true,"created_at":"2026-11-28T08:02:00Z"}"#)
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport), session: chat)
        await store.refresh()

        #expect(await store.send("later please", mode: .afterRun))
        let post = try #require(transport.sentRequests.first { $0.httpMethod == "POST" && $0.url?.path.hasSuffix("/messages") == true })
        #expect(post.jsonBody?["steer"] == .bool(false))
        #expect(post.jsonBody?["content"] == .string("later please"))
        #expect(store.pending.isEmpty)
    }

    @Test func stopCancelsTheTurnAndRestoresAWithdrawnPrompt() async {
        let running = #"{"task_id":"t1","status":"queued","supports_queue":true}"#
        let transport = transport(pending: running)
        transport.respond(
            "POST", "/api/tasks/t1/cancel",
            json:
                #"{"id":"t1","status":"cancelled","cancelled_chat_message":{"chat_session_id":"s1","message_id":"m1","content":"Hi","restore_to_input":true}}"#
        )
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport), session: chat)
        await store.refresh()
        #expect(store.isAgentWorking)

        // The server now reports the session idle.
        transport.respond("GET", "/api/chat/sessions/s1/pending-task", json: "{}")
        await store.stop()
        #expect(!store.isAgentWorking)
        #expect(store.restoredDraft == "Hi")
        store.consumeRestoredDraft()
        #expect(store.restoredDraft == nil)
    }

    @Test func uploadsGoAsMultipartAndAreLinkedFromTheMessage() async throws {
        let transport = transport()
        transport.respond(
            "POST", "/api/upload-file",
            json: #"{"id":"a1","filename":"shot.png","url":"https://s3/a1","download_url":"https://s3/a1?sig","content_type":"image/png"}"#)
        transport.respond(
            "POST", "/api/chat/sessions/s1/messages", json: #"{"message_id":"m3","task_id":"t2","created_at":"2026-11-28T08:02:00Z"}"#)
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport), session: chat)
        await store.refresh()

        await store.attach(Data([0x89, 0x50]), filename: "shot.png", contentType: "image/png")
        #expect(store.draftAttachments.first?.attachment?.id == "a1")
        #expect(!store.willSteer)

        let upload = try #require(transport.sentRequests.first { $0.url?.path == "/api/upload-file" })
        let contentType = try #require(upload.value(forHTTPHeaderField: "Content-Type"))
        #expect(contentType.hasPrefix("multipart/form-data; boundary="))
        let body = String(decoding: upload.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains(#"name="file"; filename="shot.png""#))
        #expect(body.contains(#"name="chat_session_id""#))

        #expect(await store.send(""))
        let post = try #require(transport.sentRequests.last { $0.httpMethod == "POST" && $0.url?.path.hasSuffix("/messages") == true })
        #expect(post.jsonBody?["attachment_ids"] == .array([.string("a1")]))
        #expect(post.jsonBody?["content"] == .string("![shot.png](/api/attachments/a1/download)"))
        #expect(store.draftAttachments.isEmpty)
        #expect(store.pending.isEmpty)
    }

    @Test func taskEventsForThisSessionRefreshTheRunningTurn() async {
        let transport = transport()
        let store = ChatConversationStore(api: APIClient(server: server, transport: transport), session: chat)
        await store.refresh()
        let before = transport.sentRequests.count
        await store.apply(RealtimeEvent(type: "task:dispatch", payload: .strings(["task_id": "t9", "chat_session_id": "other"])))
        await store.apply(RealtimeEvent(type: "task:message", payload: .strings(["task_id": "t9", "chat_session_id": "s1"])))
        #expect(transport.sentRequests.count == before)
        transport.respond("GET", "/api/chat/sessions/s1/pending-task", json: #"{"task_id":"t9","status":"dispatched"}"#)
        await store.apply(RealtimeEvent(type: "task:dispatch", payload: .strings(["task_id": "t9", "chat_session_id": "s1"])))
        #expect(store.pendingTask.taskID == "t9")
    }

    @Test func sessionListPinsArchivesAndRollsBackOnFailure() async throws {
        let transport = MockTransport()
        transport.respond(
            "GET", "/api/chat/sessions",
            json: #"""
                [{"id":"s1","agent_id":"ag1","title":"One","status":"active","has_unread":true,"created_at":"2026-11-28T08:00:00Z","updated_at":"2026-11-28T08:00:00Z"},
                 {"id":"s2","agent_id":"ag1","title":"Two","status":"active","created_at":"2026-11-28T09:00:00Z","updated_at":"2026-11-28T09:00:00Z"},
                 {"id":"s3","agent_id":"ag1","title":"Old","status":"archived","created_at":"2026-11-20T09:00:00Z","updated_at":"2026-11-20T09:00:00Z"}]
                """#)
        transport.respond(
            "PATCH", "/api/chat/sessions/s1/pin",
            json:
                #"{"id":"s1","agent_id":"ag1","title":"One","status":"active","pinned":true,"has_unread":true,"created_at":"2026-11-28T08:00:00Z","updated_at":"2026-11-28T08:00:00Z"}"#
        )
        transport.respond("PATCH", "/api/chat/sessions/s2/archive", status: 403, json: #"{"message":"nope"}"#)
        let store = ChatSessionsStore(api: APIClient(server: server, transport: transport))
        await store.refresh()
        #expect(transport.sentRequests.first?.url?.query == "status=all")
        #expect(store.visibleSessions.map(\.id) == ["s2", "s1"])
        #expect(store.archivedSessions.map(\.id) == ["s3"])

        await store.setPinned(true, for: try #require(store.session(id: "s1")))
        #expect(store.visibleSessions.map(\.id) == ["s1", "s2"])
        let pin = try #require(transport.sentRequests.last)
        #expect(pin.jsonBody?["pinned"] == .bool(true))

        await store.setArchived(true, for: try #require(store.session(id: "s2")))
        #expect(store.visibleSessions.map(\.id) == ["s1", "s2"])
        #expect(store.mutationError == "nope")
    }
}
