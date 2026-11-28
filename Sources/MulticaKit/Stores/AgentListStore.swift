import Foundation
import Observation

/// Which agents the list shows, as the web Agents page's scope tabs.
public enum AgentScope: String, CaseIterable, Hashable, Sendable {
    case mine, all, archived
}

/// The Agents list: every agent including archived, with 30-day run counts
/// and the daily activity behind the sparkline.
@MainActor
@Observable
public final class AgentListStore {
    public private(set) var state: LoadState<[Agent]> = .idle
    public private(set) var runCounts: [String: Int] = [:]
    public private(set) var activity: [String: [AgentActivityBucket]] = [:]
    public private(set) var mutationError: String?

    private let api: APIClient
    private let userID: String

    public init(api: APIClient, userID: String) {
        self.api = api
        self.userID = userID
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        async let counts = try? api.agentRunCounts()
        async let buckets = try? api.agentActivity30d()
        do {
            state = .loaded(try await api.agents(includeArchived: true))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
        if let counts = await counts { runCounts = Dictionary(counts.map { ($0.agentID, $0.runCount) }) { a, _ in a } }
        if let buckets = await buckets { activity = Dictionary(grouping: buckets, by: \.agentID) }
    }

    /// Scope counts always come from the full list. Archived ignores ownership.
    public func count(_ scope: AgentScope) -> Int { Self.filter(state.value ?? [], scope: scope, userID: userID).count }

    public func agents(in scope: AgentScope, matching query: String = "") -> [Agent] {
        let scoped = Self.filter(state.value ?? [], scope: scope, userID: userID)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let matched =
            trimmed.isEmpty
            ? scoped
            : scoped.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed) || $0.description.localizedCaseInsensitiveContains(trimmed)
            }
        return matched.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    nonisolated static func filter(_ agents: [Agent], scope: AgentScope, userID: String) -> [Agent] {
        agents.filter { agent in
            switch scope {
            case .archived: agent.isArchived
            case .all: !agent.isArchived
            case .mine: !agent.isArchived && agent.ownerID == userID
            }
        }
    }

    /// The last `days` days of finished runs, oldest first, with empty days filled in.
    public func series(for agentID: String, days: Int = 7, now: Date = Date()) -> [Int] {
        Self.dailySeries(activity[agentID] ?? [], days: days, now: now).map(\.taskCount)
    }

    nonisolated static func dailySeries(_ buckets: [AgentActivityBucket], days: Int, now: Date) -> [AgentActivityBucket] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let today = calendar.startOfDay(for: now)
        let byDay = Dictionary(buckets.map { (calendar.startOfDay(for: $0.bucketAt), $0) }) { a, b in
            AgentActivityBucket(
                agentID: a.agentID, bucketAt: a.bucketAt, taskCount: a.taskCount + b.taskCount, failedCount: a.failedCount + b.failedCount,
                completedCount: a.completedCount + b.completedCount, cancelledCount: a.cancelledCount + b.cancelledCount)
        }
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return byDay[day] ?? AgentActivityBucket(agentID: buckets.first?.agentID ?? "", bucketAt: day, taskCount: 0)
        }
    }

    public func archive(_ agent: Agent) async { await mutate(agent) { try await self.api.archiveAgent(id: agent.id) } }
    public func restore(_ agent: Agent) async { await mutate(agent) { try await self.api.restoreAgent(id: agent.id) } }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "agent" { await refresh() }
    }

    private func mutate(_ agent: Agent, _ request: @escaping () async throws -> Agent) async {
        do {
            let updated = try await request()
            if var list = state.value, let index = list.firstIndex(where: { $0.id == agent.id }) {
                list[index] = updated
                state = .loaded(list)
            }
        } catch {
            mutationError = error.userMessage
        }
    }
}
