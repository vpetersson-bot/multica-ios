import Foundation
import Observation

/// The agent runs on one issue: what is running or queued now, and the
/// history, kept live by `task:*` events.
@MainActor
@Observable
public final class IssueRunsStore {
    public let issueID: String
    public private(set) var state: LoadState<[AgentTask]> = .idle
    /// Runs a cancel request is in flight for.
    public private(set) var cancelling: Set<String> = []
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient, issueID: String) {
        self.api = api
        self.issueID = issueID
    }

    /// Running first, then dispatched/parked, then queued; oldest first within each, like web.
    public var activeRuns: [AgentTask] {
        (state.value ?? []).filter(\.status.isActive).sorted { lhs, rhs in
            let l = Self.activeRank(lhs.status)
            let r = Self.activeRank(rhs.status)
            if l != r { return l < r }
            return (lhs.createdAt ?? .distantPast) < (rhs.createdAt ?? .distantPast)
        }
    }

    /// Finished runs, newest first; on a tie failed ranks above cancelled above completed.
    public var pastRuns: [AgentTask] {
        (state.value ?? []).filter(\.status.isTerminal).sorted { lhs, rhs in
            let l = lhs.completedAt ?? lhs.createdAt ?? .distantPast
            let r = rhs.completedAt ?? rhs.createdAt ?? .distantPast
            if l != r { return l > r }
            return Self.pastRank(lhs.status) < Self.pastRank(rhs.status)
        }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.issueTaskRuns(issueID: issueID))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Stops a run. The row keeps its status until the server confirms, then
    /// takes the cancelled task it answers with.
    public func cancel(_ task: AgentTask) async {
        guard !cancelling.contains(task.id) else { return }
        cancelling.insert(task.id)
        defer { cancelling.remove(task.id) }
        do {
            let cancelled = try await api.cancelIssueTask(issueID: task.issueID.isEmpty ? issueID : task.issueID, taskID: task.id)
            replace(cancelled)
        } catch {
            mutationError = error.userMessage
        }
    }

    public func clearError() { mutationError = nil }

    /// Any lifecycle event for a run on this issue refetches the list.
    /// `task:message` streams transcript rows and leaves the list alone.
    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "task", event.type != "task:message", event.type != "task:progress",
            event.type != "task:usage"
        else { return }
        let eventIssueID = event.payload?["issue_id"]?.stringValue
        let eventTaskID = event.payload?["task_id"]?.stringValue
        let known = eventTaskID.map { id in state.value?.contains { $0.id == id } ?? false } ?? false
        guard eventIssueID == issueID || known else { return }
        await refresh()
    }

    private func replace(_ task: AgentTask) {
        guard var list = state.value else { return }
        if let index = list.firstIndex(where: { $0.id == task.id }) {
            list[index] = task
        } else {
            list.append(task)
        }
        state = .loaded(list)
    }

    private static func activeRank(_ status: TaskStatus) -> Int {
        switch status {
        case .running: 0
        case .dispatched, .waitingLocalDirectory: 1
        default: 2
        }
    }

    private static func pastRank(_ status: TaskStatus) -> Int {
        switch status {
        case .failed: 0
        case .cancelled: 1
        default: 2
        }
    }
}
