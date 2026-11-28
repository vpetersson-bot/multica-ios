import Foundation
import Observation

/// One run's transcript, streaming in over `task:message` while it runs.
@MainActor
@Observable
public final class RunTranscriptStore {
    public private(set) var task: AgentTask
    public private(set) var messages: LoadState<[TaskMessage]> = .idle
    public private(set) var isCancelling = false
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient, task: AgentTask) {
        self.api = api
        self.task = task
    }

    public var isLive: Bool { task.status.isActive }

    /// The transcript folded into readable steps.
    public var steps: [TranscriptStep] { TranscriptStep.build(messages.value ?? []) }

    public func refresh() async {
        if messages.value == nil { messages = .loading }
        do {
            let fetched = try await api.taskMessages(taskID: task.id)
            // Keep rows that streamed in while the request was in flight.
            messages = .loaded(TranscriptStep.merge(fetched, with: messages.value ?? []))
        } catch is CancellationError {
        } catch {
            if messages.value == nil { messages = .failed(error.userMessage) }
        }
    }

    /// Stops the run. Issue runs go through the issue route the web log uses;
    /// chat turns and other runs through the task route.
    public func cancel() async {
        guard !isCancelling, task.status.isActive else { return }
        isCancelling = true
        defer { isCancelling = false }
        do {
            if !task.issueID.isEmpty {
                task = try await api.cancelIssueTask(issueID: task.issueID, taskID: task.id)
            } else {
                let response = try await api.cancelTask(id: task.id)
                task.status = response.task?.status ?? .cancelled
            }
        } catch {
            mutationError = error.userMessage
        }
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "task", event.payload?["task_id"]?.stringValue == task.id else { return }
        switch event.type {
        case "task:message":
            guard let message = event.decodePayload(TaskMessage.self) else { return }
            messages = .loaded(TranscriptStep.merge(messages.value ?? [], with: [message]))
            // Output means the agent is working, even if the running event was missed.
            if task.status == .queued || task.status == .dispatched || task.status == .waitingLocalDirectory {
                task.status = .running
                task.startedAt = task.startedAt ?? .now
            }
        case "task:dispatch":
            task.status = .dispatched
            task.dispatchedAt = task.dispatchedAt ?? .now
        case "task:completed", "task:failed", "task:cancelled":
            task.status = event.payload?["status"]?.stringValue.map(TaskStatus.init(rawValue:)) ?? Self.status(for: event.type)
            task.completedAt = task.completedAt ?? .now
            if let reason = event.payload?["failure_reason"]?.stringValue { task.failureReason = reason }
            // The final rows may have raced the terminal event; fetch the authoritative list.
            await refresh()
        case "task:running", "task:queued", "task:waiting_local_directory":
            if let status = event.payload?["status"]?.stringValue {
                task.status = TaskStatus(rawValue: status)
            } else if event.type == "task:running" {
                task.status = .running
            }
            if task.status == .running { task.startedAt = task.startedAt ?? .now }
        default:
            break
        }
    }

    private static func status(for type: String) -> TaskStatus {
        switch type {
        case "task:completed": .completed
        case "task:failed": .failed
        default: .cancelled
        }
    }
}
