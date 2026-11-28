import Foundation
import Observation

@MainActor
@Observable
public final class ChatSessionsStore {
    public private(set) var state: LoadState<[ChatSession]> = .idle
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    /// Active sessions, pinned first, then most recent activity.
    public var visibleSessions: [ChatSession] {
        sorted((state.value ?? []).filter { $0.status == "active" })
    }

    /// Archived sessions, most recent first.
    public var archivedSessions: [ChatSession] {
        (state.value ?? []).filter { $0.status == "archived" }.sorted { Self.activity($0) > Self.activity($1) }
    }

    public var unreadCount: Int { visibleSessions.filter(\.hasUnread).count }

    public func session(id: String) -> ChatSession? { state.value?.first { $0.id == id } }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            // Like web: fetch every status once and split active from archived here.
            state = .loaded(try await api.chatSessions(status: "all"))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func startSession(agentID: String) async throws -> ChatSession {
        let session = try await api.createChatSession(agentID: agentID)
        await refresh()
        return session
    }

    public func rename(_ session: ChatSession, to title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != session.title else { return }
        await mutate(session.id, optimistic: { $0.title = trimmed }) {
            try await self.api.renameChatSession(id: session.id, title: trimmed)
        }
    }

    public func setPinned(_ pinned: Bool, for session: ChatSession) async {
        await mutate(session.id, optimistic: { $0.pinned = pinned }) {
            try await self.api.setChatSessionPinned(id: session.id, pinned: pinned)
        }
    }

    /// Archiving also clears the unread state, as the server does for archived rows.
    public func setArchived(_ archived: Bool, for session: ChatSession) async {
        await mutate(
            session.id,
            optimistic: {
                $0.status = archived ? "archived" : "active"
                if archived {
                    $0.hasUnread = false
                    $0.unreadCount = 0
                }
            }
        ) {
            try await self.api.setChatSessionArchived(id: session.id, archived: archived)
        }
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "chat" { await refresh() }
    }

    /// Applies a change at once, then takes the server's row, or rolls back.
    private func mutate(
        _ id: String, optimistic: (inout ChatSession) -> Void, request: () async throws -> ChatSession
    ) async {
        let previous = state.value
        replace(id, optimistic)
        do {
            let updated = try await request()
            replace(id) { $0 = updated }
        } catch {
            if let previous { state = .loaded(previous) }
            mutationError = error.userMessage
        }
    }

    private func replace(_ id: String, _ transform: (inout ChatSession) -> Void) {
        guard var list = state.value, let index = list.firstIndex(where: { $0.id == id }) else { return }
        transform(&list[index])
        state = .loaded(list)
    }

    private func sorted(_ sessions: [ChatSession]) -> [ChatSession] {
        sessions.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return Self.activity(lhs) > Self.activity(rhs)
        }
    }

    private static func activity(_ session: ChatSession) -> Date {
        session.lastMessage?.createdAt ?? session.updatedAt
    }
}

/// One conversation with an agent.
@MainActor
@Observable
public final class ChatConversationStore {
    public struct PendingMessage: Identifiable, Hashable, Sendable {
        public let id: UUID
        public var content: String
        public var attachmentIDs: [String]
        public var mode: SendMode
        public var failed: Bool
    }

    /// How a message sent while the agent works is delivered.
    public enum SendMode: Hashable, Sendable {
        /// Let the server decide, as web does: join the running turn when it
        /// can, otherwise start after it.
        case automatic
        /// Start a new turn after the running one ("queue").
        case afterRun
    }

    /// A file picked in the composer, uploaded straight away like on web.
    public struct DraftAttachment: Identifiable, Hashable, Sendable {
        public enum State: Hashable, Sendable {
            case uploading
            case uploaded(Attachment)
            case failed(String)
        }

        public let id: UUID
        public var filename: String
        public var contentType: String
        public var state: State

        public var attachment: Attachment? {
            if case .uploaded(let attachment) = state { return attachment }
            return nil
        }
    }

    public private(set) var session: ChatSession
    public private(set) var messages: LoadState<[ChatMessage]> = .idle
    /// Messages sent but not yet confirmed, shown with a sending/retry state.
    public private(set) var pending: [PendingMessage] = []
    /// The running turn and the follow-ups queued behind it, from the server.
    public private(set) var pendingTask: ChatPendingTask = .idle
    public private(set) var draftAttachments: [DraftAttachment] = []
    public private(set) var isStopping = false
    /// A withdrawn prompt the server handed back after Stop; the composer takes it.
    public private(set) var restoredDraft: String?
    public private(set) var mutationError: String?

    private let api: APIClient
    /// Set between an accepted send and the pending-task fetch that confirms it,
    /// so the typing indicator doesn't flicker off in between.
    private var awaitingReply = false

    public init(api: APIClient, session: ChatSession) {
        self.api = api
        self.session = session
    }

    /// True while the agent has a turn queued or running in this session.
    public var isAgentWorking: Bool { pendingTask.isWorking || awaitingReply }

    /// Whether the composer may send while the agent works. Older servers
    /// can't accept follow-ups, so they only offer Stop.
    public var canSendWhileWorking: Bool { !isAgentWorking || pendingTask.supportsQueue }

    /// A send right now would be read by the running turn rather than start a new one.
    /// Attachments always start a new turn: steering carries text only.
    public var willSteer: Bool {
        isAgentWorking && pendingTask.canSupplement == true && draftAttachments.isEmpty
    }

    public var isUploading: Bool { draftAttachments.contains { $0.state == .uploading } }

    /// Suggestions from the latest reply, offered only once the agent is idle.
    public var quickActions: [ChatQuickAction] {
        guard !isAgentWorking, pending.isEmpty, let last = messages.value?.last, last.role == .assistant else { return [] }
        return last.quickActions
    }

    public func refresh() async {
        if messages.value == nil { messages = .loading }
        do {
            async let list = api.chatMessages(sessionID: session.id)
            async let task = api.pendingChatTask(sessionID: session.id)
            messages = .loaded((try await list).sorted { $0.createdAt < $1.createdAt })
            if let task = try? await task { applyPendingTask(task) }
            try? await api.markChatSessionRead(sessionID: session.id)
        } catch is CancellationError {
        } catch {
            if messages.value == nil { messages = .failed(error.userMessage) }
        }
    }

    public func refreshPendingTask() async {
        if let task = try? await api.pendingChatTask(sessionID: session.id) { applyPendingTask(task) }
    }

    /// Takes a newer copy of the session (e.g. after a rename elsewhere).
    public func update(session: ChatSession) {
        guard session.id == self.session.id else { return }
        self.session = session
    }

    // MARK: Sending

    /// Sends the draft and any uploaded attachments. Returns false when
    /// nothing was sent (empty, still uploading, or the server can't take a
    /// follow-up right now), so the caller keeps the draft.
    @discardableResult
    public func send(_ content: String, mode: SendMode = .automatic) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = draftAttachments.compactMap(\.attachment)
        guard !trimmed.isEmpty || !attachments.isEmpty, !isUploading, canSendWhileWorking else { return false }
        // Like web, uploads are referenced from the message body as well as bound by ID.
        let links = attachments.map { ($0.isImage ? "!" : "") + "[\($0.filename)](\($0.markdownLink))" }
        let body = ([trimmed] + links).filter { !$0.isEmpty }.joined(separator: "\n\n")
        draftAttachments.removeAll()
        let message = PendingMessage(id: UUID(), content: body, attachmentIDs: attachments.map(\.id), mode: mode, failed: false)
        pending.append(message)
        await deliver(message)
        return true
    }

    /// Sends a quick-action suggestion as the next message.
    public func send(_ action: ChatQuickAction) async {
        await send(action.prompt)
    }

    public func retry(_ message: PendingMessage) async {
        guard let index = pending.firstIndex(where: { $0.id == message.id }) else { return }
        pending[index].failed = false
        await deliver(pending[index])
    }

    public func discard(_ message: PendingMessage) {
        pending.removeAll { $0.id == message.id }
    }

    private func deliver(_ message: PendingMessage) async {
        do {
            let response = try await api.sendChatMessage(
                sessionID: session.id, content: message.content, queue: message.mode == .afterRun,
                attachmentIDs: message.attachmentIDs)
            pending.removeAll { $0.id == message.id }
            if response.steered != true { seedPendingTask(from: response) }
            await refresh()
        } catch {
            if let index = pending.firstIndex(where: { $0.id == message.id }) { pending[index].failed = true }
        }
    }

    /// Shows the accepted turn as running right away; the server's pending
    /// task replaces this on the next fetch.
    private func seedPendingTask(from response: SendChatMessageResponse) {
        awaitingReply = true
        if response.supportsQueue == true { pendingTask.supportsQueue = true }
        if pendingTask.taskID == nil {
            pendingTask.taskID = response.taskID
            pendingTask.status = .queued
            pendingTask.createdAt = response.createdAt
        } else if response.queued == true, !pendingTask.queuedTasks.contains(where: { $0.taskID == response.taskID }) {
            pendingTask.queuedTasks.append(
                ChatPendingTask.QueuedTask(taskID: response.taskID, createdAt: response.createdAt, messageID: response.messageID))
        }
    }

    private func applyPendingTask(_ task: ChatPendingTask) {
        pendingTask = task
        awaitingReply = false
    }

    // MARK: Stop and queue

    /// Stops the running turn. If the agent never saw the prompt, the server
    /// withdraws it and the text comes back to the composer.
    public func stop() async {
        guard let taskID = pendingTask.taskID, !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        do {
            let response = try await api.cancelTask(id: taskID)
            if let restored = response.cancelledChatMessage, restored.chatSessionID == session.id {
                if restored.restoreToInput { restoredDraft = restored.content }
                if case .loaded(let list) = messages {
                    messages = .loaded(list.filter { $0.id != restored.messageID })
                }
            }
            applyPendingTask(ChatPendingTask(supportsQueue: pendingTask.supportsQueue, canSupplement: pendingTask.canSupplement))
        } catch {
            // Usually the turn finished first; the refresh below shows the outcome.
        }
        await refresh()
    }

    /// The composer took the restored draft.
    public func consumeRestoredDraft() { restoredDraft = nil }

    /// Withdraws a queued follow-up before it starts.
    public func removeQueued(_ task: ChatPendingTask.QueuedTask) async {
        let previous = pendingTask
        pendingTask.queuedTasks.removeAll { $0.taskID == task.taskID }
        do {
            try await api.cancelTask(id: task.taskID, queuedAction: .remove, sessionID: session.id)
        } catch {
            pendingTask = previous
            mutationError = error.userMessage
        }
        await refresh()
    }

    /// Moves a queued follow-up to the front of the queue.
    public func prioritizeQueued(_ task: ChatPendingTask.QueuedTask) async {
        do {
            try await api.prioritizeQueuedChatTask(sessionID: session.id, taskID: task.taskID)
        } catch {
            mutationError = error.userMessage
        }
        await refreshPendingTask()
    }

    // MARK: Attachments

    /// Uploads a picked file into this session. It is sent with the next message.
    public func attach(_ data: Data, filename: String, contentType: String) async {
        let draft = DraftAttachment(id: UUID(), filename: filename, contentType: contentType, state: .uploading)
        draftAttachments.append(draft)
        do {
            let attachment = try await api.uploadFile(data, filename: filename, contentType: contentType, chatSessionID: session.id)
            setAttachmentState(draft.id, .uploaded(attachment))
        } catch {
            setAttachmentState(draft.id, .failed(error.userMessage))
        }
    }

    public func removeAttachment(_ id: UUID) {
        draftAttachments.removeAll { $0.id == id }
    }

    private func setAttachmentState(_ id: UUID, _ state: DraftAttachment.State) {
        guard let index = draftAttachments.firstIndex(where: { $0.id == id }) else { return }
        draftAttachments[index].state = state
    }

    public func clearError() { mutationError = nil }

    // MARK: Realtime

    public func apply(_ event: RealtimeEvent) async {
        guard event.payload?["chat_session_id"]?.stringValue == session.id else { return }
        switch event.type {
        case "chat:done", "chat:cancel_finalized", "chat:message", "chat:quick_actions":
            await refresh()
        case "task:message", "task:progress", "task:usage":
            break
        default:
            // task:queued / dispatch / running / completed / failed / cancelled
            if event.domain == "task" { await refreshPendingTask() }
        }
    }
}
