import Foundation
import Observation

@MainActor
@Observable
public final class ChatSessionsStore {
    public private(set) var state: LoadState<[ChatSession]> = .idle

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    /// Active sessions, pinned first, then most recent activity.
    public var visibleSessions: [ChatSession] {
        (state.value ?? []).filter { $0.status == "active" }.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            let l = lhs.lastMessage?.createdAt ?? lhs.updatedAt
            let r = rhs.lastMessage?.createdAt ?? rhs.updatedAt
            return l > r
        }
    }

    public var unreadCount: Int { visibleSessions.filter(\.hasUnread).count }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.chatSessions())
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

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "chat" { await refresh() }
    }
}

/// One conversation with an agent.
@MainActor
@Observable
public final class ChatConversationStore {
    public struct PendingMessage: Identifiable, Hashable, Sendable {
        public let id: UUID
        public var content: String
        public var failed: Bool
    }

    public let session: ChatSession
    public private(set) var messages: LoadState<[ChatMessage]> = .idle
    /// Messages sent but not yet confirmed, shown with a sending/retry state.
    public private(set) var pending: [PendingMessage] = []
    /// True between sending and the agent's reply (`chat:done`).
    public private(set) var isAgentWorking = false

    private let api: APIClient

    public init(api: APIClient, session: ChatSession) {
        self.api = api
        self.session = session
    }

    public func refresh() async {
        if messages.value == nil { messages = .loading }
        do {
            let list = try await api.chatMessages(sessionID: session.id)
            messages = .loaded(list.sorted { $0.createdAt < $1.createdAt })
            try? await api.markChatSessionRead(sessionID: session.id)
        } catch is CancellationError {
        } catch {
            if messages.value == nil { messages = .failed(error.userMessage) }
        }
    }

    public func send(_ content: String) async {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pendingMessage = PendingMessage(id: UUID(), content: trimmed, failed: false)
        pending.append(pendingMessage)
        await deliver(pendingMessage)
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
            _ = try await api.sendChatMessage(sessionID: session.id, content: message.content)
            pending.removeAll { $0.id == message.id }
            isAgentWorking = true
            await refresh()
        } catch {
            if let index = pending.firstIndex(where: { $0.id == message.id }) { pending[index].failed = true }
        }
    }

    public func apply(_ event: RealtimeEvent) async {
        guard event.payload?["chat_session_id"]?.stringValue == session.id else { return }
        switch event.type {
        case "chat:done", "chat:cancel_finalized":
            isAgentWorking = false
            await refresh()
        case "chat:message":
            await refresh()
        default:
            break
        }
    }
}
