import Foundation
import Observation

/// The workspace usage dashboard: cost and tokens per day, the agents and
/// models behind them, time spent and run outcomes.
@MainActor
@Observable
public final class UsageDashboardStore {
    public private(set) var window: UsageWindow = .month
    public private(set) var usageDaily: [UsageRow] = []
    public private(set) var usageByAgent: [UsageRow] = []
    public private(set) var runTimeByAgent: [RunTimeRow] = []
    public private(set) var runTimeDaily: [RunTimeRow] = []
    public private(set) var failuresByAgent: [FailureRow] = []
    public private(set) var state: LoadState<Void> = .idle

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var total: UsagePoint { UsageSummary.total(usageDaily) }
    public var dailyPoints: [UsagePoint] { UsageSummary.daily(usageDaily, days: window.days) }
    public var agentPoints: [UsagePoint] { UsageSummary.byAgent(usageByAgent) }
    public var modelPoints: [UsagePoint] { UsageSummary.byModel(usageDaily) }

    public var runs: Int { runTimeDaily.reduce(0) { $0 + $1.taskCount } }
    public var failedRuns: Int { runTimeDaily.reduce(0) { $0 + $1.failedCount } }
    public var totalSeconds: Double { runTimeDaily.reduce(0) { $0 + $1.totalSeconds } }

    /// Share of finished runs that succeeded, nil without runs.
    public var successRate: Double? {
        let all = failuresByAgent.reduce(0) { $0 + $1.taskCount }
        guard all > 0 else { return nil }
        let succeeded = failuresByAgent.filter { $0.failureReason.isEmpty }.reduce(0) { $0 + $1.taskCount }
        return Double(succeeded) / Double(all)
    }

    /// Agents by time spent, longest first.
    public var agentTime: [RunTimeRow] { runTimeByAgent.sorted { $0.totalSeconds > $1.totalSeconds } }

    /// Failure reasons across agents, most frequent first; the succeeded bucket excluded.
    public var failureReasons: [FailureCount] {
        var counts: [String: Int] = [:]
        for row in failuresByAgent where !row.failureReason.isEmpty { counts[row.failureReason, default: 0] += row.taskCount }
        return counts.map { FailureCount(reason: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.reason < $1.reason }
    }

    public func setWindow(_ window: UsageWindow) async {
        self.window = window
        await refresh()
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        let days = window.days
        async let daily = api.dashboardUsageDaily(days: days)
        async let byAgent = try? api.dashboardUsageByAgent(days: days)
        async let runTime = try? api.dashboardAgentRunTime(days: days)
        async let runTimeDaily = try? api.dashboardRunTimeDaily(days: days)
        async let failures = try? api.dashboardFailuresByAgent(days: days)
        do {
            usageDaily = try await daily
            state = .loaded(())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
        usageByAgent = await byAgent ?? usageByAgent
        runTimeByAgent = await runTime ?? runTimeByAgent
        self.runTimeDaily = await runTimeDaily ?? self.runTimeDaily
        failuresByAgent = await failures ?? failuresByAgent
    }
}

public struct FailureCount: Hashable, Sendable, Identifiable {
    public var reason: String
    public var count: Int

    public var id: String { reason }
}
