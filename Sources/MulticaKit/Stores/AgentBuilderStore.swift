import Foundation
import Observation

/// AI-assisted agent creation: a conversation with the workspace's builder
/// agent that converges on an `AgentDraft`, which the person reviews and
/// creates. Each turn carries the current draft and the skills and members
/// the builder may pick from, as on web.
@MainActor
@Observable
public final class AgentBuilderStore {
    public private(set) var session: AgentBuilderSession?
    public private(set) var messages: [ChatMessage] = []
    public var draft = AgentDraft()
    public private(set) var isStarting = false
    public private(set) var isAwaitingReply = false
    public private(set) var errorMessage: String?

    private let api: APIClient
    private var skills: [SkillSummary] = []
    private var members: [Member] = []
    private var runtime: AgentRuntime?
    private var appliedMessageIDs: Set<String> = []

    public init(api: APIClient) {
        self.api = api
    }

    /// The conversation as people read it: requests without their wire wrapper, replies without the draft block.
    public var transcript: [BuilderTurn] {
        messages.map { message in
            let text =
                message.role == .user
                ? AgentDraft.decodeBuilderInput(message.content) : AgentDraft.strippingDraft(from: message.content)
            return BuilderTurn(id: message.id, isUser: message.role == .user, text: text)
        }
    }

    public func start(runtime: AgentRuntime, skills: [SkillSummary], members: [Member]) async {
        self.runtime = runtime
        self.skills = skills
        self.members = members
        isStarting = true
        defer { isStarting = false }
        do {
            session = try await api.createAgentBuilderSession(runtimeID: runtime.id)
        } catch {
            errorMessage = error.userMessage
        }
    }

    @discardableResult
    public func send(_ request: String) async -> Bool {
        let trimmed = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let session, !trimmed.isEmpty else { return false }
        let content = draft.builderInput(request: trimmed, runtime: runtime, skills: skills, members: members)
        do {
            _ = try await api.sendChatMessage(sessionID: session.sessionID, content: content)
            isAwaitingReply = true
            await refresh()
            return true
        } catch {
            errorMessage = error.userMessage
            return false
        }
    }

    /// Reloads the conversation and applies the newest unapplied draft.
    public func refresh() async {
        guard let session, let loaded = try? await api.chatMessages(sessionID: session.sessionID) else { return }
        messages = loaded
        if let last = loaded.last, last.role != .user { isAwaitingReply = false }
        applyLatestDraft()
    }

    /// Polls while a reply is outstanding; realtime chat events also call `refresh`.
    public func waitForReply(pollInterval: Duration = .seconds(2), timeout: Duration = .seconds(300)) async {
        let deadline = ContinuousClock.now + timeout
        while isAwaitingReply, ContinuousClock.now < deadline {
            try? await Task.sleep(for: pollInterval)
            if Task.isCancelled { return }
            await refresh()
        }
    }

    func applyLatestDraft() {
        guard let reply = messages.last(where: { $0.role != .user && $0.content.contains("</agent_draft>") }),
            !appliedMessageIDs.contains(reply.id)
        else { return }
        appliedMessageIDs.insert(reply.id)
        if let merged = draft.merging(
            reply: reply.content, validSkillIDs: Set(skills.map(\.id)), validMemberIDs: Set(members.map(\.userID)))
        {
            draft = merged
        }
    }

    public func create() async -> Agent? {
        guard let runtime else { return nil }
        do {
            return try await api.createAgent(draft.createRequest(runtimeID: runtime.id))
        } catch {
            errorMessage = error.userMessage
            return nil
        }
    }

    public func clearError() { errorMessage = nil }
}

public struct BuilderTurn: Hashable, Sendable, Identifiable {
    public var id: String
    public var isUser: Bool
    public var text: String
}
