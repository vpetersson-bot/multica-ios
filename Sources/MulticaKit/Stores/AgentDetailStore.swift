import Foundation
import Observation

/// One agent's page: its record, recent runs, 30-day activity and, once
/// revealed, its env. Writes answer with the updated agent.
@MainActor
@Observable
public final class AgentDetailStore {
    public private(set) var agent: LoadState<Agent>
    public private(set) var tasks: [AgentTask] = []
    public private(set) var activity: [AgentActivityBucket] = []
    /// nil until the person asks to see it; reading it is audited.
    public private(set) var env: [String: String]?
    public private(set) var isSaving = false
    public private(set) var mutationError: String?

    public let agentID: String
    private let api: APIClient

    public init(api: APIClient, agentID: String, initial: Agent? = nil) {
        self.api = api
        self.agentID = agentID
        self.agent = initial.map { .loaded($0) } ?? .idle
    }

    public var activeTasks: [AgentTask] { tasks.filter(\.status.isActive) }

    /// Runs, successes and failures over the 30-day window.
    public var activityTotals: (runs: Int, completed: Int, failed: Int) {
        activity.reduce((0, 0, 0)) { ($0.0 + $1.taskCount, $0.1 + $1.completedCount, $0.2 + $1.failedCount) }
    }

    public func refresh() async {
        if agent.value == nil { agent = .loading }
        async let tasks = try? api.agentTasks(id: agentID)
        async let buckets = try? api.agentActivity30d()
        do {
            agent = .loaded(try await api.agent(id: agentID))
        } catch is CancellationError {
        } catch {
            if agent.value == nil { agent = .failed(error.userMessage) }
        }
        if let tasks = await tasks { self.tasks = tasks.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) } }
        if let buckets = await buckets {
            activity = AgentListStore.dailySeries(buckets.filter { $0.agentID == agentID }, days: 30, now: Date())
        }
    }

    @discardableResult
    public func update(_ body: UpdateAgentRequest) async -> Bool {
        await write { try await self.api.updateAgent(id: self.agentID, body) }
    }

    @discardableResult
    public func archive() async -> Bool { await write { try await self.api.archiveAgent(id: self.agentID) } }

    @discardableResult
    public func restore() async -> Bool { await write { try await self.api.restoreAgent(id: self.agentID) } }

    public func cancelAllTasks() async {
        do {
            _ = try await api.cancelAgentTasks(id: agentID)
            if let tasks = try? await api.agentTasks(id: agentID) { self.tasks = tasks }
        } catch {
            mutationError = error.userMessage
        }
    }

    /// Replaces the assigned skills, then reloads the agent for their summaries.
    public func setSkills(_ ids: [String]) async {
        do {
            try await api.setAgentSkills(id: agentID, skillIDs: ids)
            agent = .loaded(try await api.agent(id: agentID))
        } catch {
            mutationError = error.userMessage
        }
    }

    public func setSkill(_ skillID: String, enabled: Bool) async {
        let previous = agent.value
        if var current = previous, let index = current.skills.firstIndex(where: { $0.id == skillID }) {
            current.skills[index].enabled = enabled
            agent = .loaded(current)
        }
        do {
            try await api.setAgentSkillEnabled(agentID: agentID, skillID: skillID, enabled: enabled)
        } catch {
            if let previous { agent = .loaded(previous) }
            mutationError = error.userMessage
        }
    }

    public func revealEnv() async {
        do {
            env = try await api.agentEnv(id: agentID).customEnv
        } catch {
            mutationError = error.userMessage
        }
    }

    /// Replaces the env map; keys left out are removed.
    @discardableResult
    public func saveEnv(_ values: [String: String]) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            env = try await api.updateAgentEnv(id: agentID, values).customEnv
            if let refreshed = try? await api.agent(id: agentID) { agent = .loaded(refreshed) }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "agent":
            if let refreshed = try? await api.agent(id: agentID) { agent = .loaded(refreshed) }
        case "task":
            if let tasks = try? await api.agentTasks(id: agentID) { self.tasks = tasks }
        default: break
        }
    }

    private func write(_ request: @escaping () async throws -> Agent) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            agent = .loaded(try await request())
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }
}

/// An env map as rows the editor can reorder and rename.
public struct EnvEntry: Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var key: String
    public var value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }

    public static func entries(from env: [String: String]) -> [EnvEntry] {
        env.sorted { $0.key < $1.key }.map { EnvEntry(key: $0.key, value: $0.value) }
    }

    /// Trimmed keys; blank keys dropped; a later duplicate wins.
    public static func map(from entries: [EnvEntry]) -> [String: String] {
        var result: [String: String] = [:]
        for entry in entries {
            let key = entry.key.trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = entry.value }
        }
        return result
    }

    /// Env names are shell identifiers.
    public static func isValidKey(_ key: String) -> Bool {
        guard let first = key.first, first == "_" || (first.isASCII && first.isLetter) else { return false }
        return key.allSatisfy { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
    }
}

/// Custom CLI arguments, one per line in the editor.
public enum CustomArgs {
    public static func parse(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
