import Foundation

// Agent runs ("tasks") and their transcripts, as the web execution log and
// transcript viewer use them.

extension APIClient {
    /// Every run on an issue, active and past.
    public func issueTaskRuns(issueID: String) async throws -> [AgentTask] {
        try await get("/api/issues/\(issueID)/task-runs")
    }

    /// Stops a run on an issue. Answers with the cancelled task.
    @discardableResult
    public func cancelIssueTask(issueID: String, taskID: String) async throws -> AgentTask {
        try await post("/api/issues/\(issueID)/tasks/\(taskID)/cancel")
    }

    /// The transcript of a run so far, ordered by `seq`.
    public func taskMessages(taskID: String) async throws -> [TaskMessage] {
        let messages: [TaskMessage] = try await get("/api/tasks/\(taskID)/messages")
        return messages.sorted { $0.seq < $1.seq }
    }

    /// What to do with a queued chat follow-up being withdrawn.
    public enum QueuedTaskAction: String, Sendable {
        /// Put the prompt back in the composer.
        case edit
        /// Drop it.
        case remove
    }

    /// Cancels any run by ID (chat turns use this). With `queuedAction`, the
    /// server only cancels if the task is still queued in `sessionID`.
    @discardableResult
    public func cancelTask(id: String, queuedAction: QueuedTaskAction? = nil, sessionID: String? = nil) async throws
        -> CancelTaskResponse
    {
        var query: [URLQueryItem] = []
        if let queuedAction, let sessionID {
            query = [
                URLQueryItem(name: "expected_status", value: "queued"),
                URLQueryItem(name: "chat_session_id", value: sessionID),
                URLQueryItem(name: "queue_action", value: queuedAction.rawValue),
            ]
        }
        return try await post("/api/tasks/\(id)/cancel", query: query)
    }
}
