import Foundation

extension APIClient {
    private struct AutopilotStatusBody: Codable, Sendable {
        var status: AutopilotStatus
    }

    private struct AutopilotWriteBody: Encodable, Sendable {
        var draft: AutopilotDraft
        var isCreate: Bool

        enum CodingKeys: String, CodingKey {
            case title, description
            case projectID = "project_id"
            case assigneeType = "assignee_type"
            case assigneeID = "assignee_id"
            case executionMode = "execution_mode"
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(draft.trimmedTitle, forKey: .title)
            try c.encode(draft.description, forKey: .description)
            // Type and id travel together: the server needs both to swap types.
            try c.encode(draft.assignee.type, forKey: .assigneeType)
            try c.encode(draft.assignee.id, forKey: .assigneeID)
            try c.encode(draft.executionMode, forKey: .executionMode)
            if let projectID = draft.projectID {
                try c.encode(projectID, forKey: .projectID)
            } else if !isCreate {
                try c.encodeNil(forKey: .projectID)
            }
        }
    }

    private struct TriggerCreateBody: Encodable, Sendable {
        var kind: AutopilotTriggerKind
        var cron_expression: String?
        var timezone: String?
        var label: String?
    }

    private struct TriggerUpdateBody: Encodable, Sendable {
        var enabled: Bool?
        var cron_expression: String?
        var timezone: String?
        var label: String?
    }

    private struct CronPreviewResponse: Decodable, Sendable {
        var next_runs: [Date]?
    }

    public func autopilots() async throws -> AutopilotList { try await get("/api/autopilots") }

    public func autopilot(id: String) async throws -> AutopilotDetail { try await get("/api/autopilots/\(id)") }

    public func createAutopilot(_ draft: AutopilotDraft) async throws -> Autopilot {
        try await post("/api/autopilots", body: AutopilotWriteBody(draft: draft, isCreate: true))
    }

    public func updateAutopilot(id: String, _ draft: AutopilotDraft) async throws -> Autopilot {
        try await patch("/api/autopilots/\(id)", body: AutopilotWriteBody(draft: draft, isCreate: false))
    }

    public func deleteAutopilot(id: String) async throws { try await perform("DELETE", "/api/autopilots/\(id)") }

    public func setAutopilotStatus(id: String, _ status: AutopilotStatus) async throws -> Autopilot {
        try await patch("/api/autopilots/\(id)", body: AutopilotStatusBody(status: status))
    }

    /// Runs the autopilot once now, regardless of its schedule. The answer
    /// is the run, which may already say it was skipped or failed; a quota
    /// refusal is an HTTP 429. Each tap sends a fresh idempotency key, as the
    /// web client does, so a retried request doesn't start a second run.
    @discardableResult
    public func triggerAutopilot(id: String) async throws -> AutopilotRun? {
        var request = try makeRequest(method: "POST", path: "/api/autopilots/\(id)/trigger", query: [], body: nil)
        request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "Idempotency-Key")
        let response: OptionalRun = try await execute(request)
        return response.run
    }

    /// Accepts an empty body from older servers.
    private struct OptionalRun: Decodable, Sendable {
        var run: AutopilotRun?
        init(from decoder: any Decoder) throws { run = try? AutopilotRun(from: decoder) }
    }

    public func autopilotRuns(id: String, limit: Int = 50, offset: Int = 0) async throws -> AutopilotRunList {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if offset > 0 { query.append(URLQueryItem(name: "offset", value: String(offset))) }
        return try await get("/api/autopilots/\(id)/runs", query: query)
    }

    public func createAutopilotTrigger(
        autopilotID: String, kind: AutopilotTriggerKind, schedule: AutopilotSchedule? = nil, label: String? = nil
    ) async throws -> AutopilotTrigger {
        let body = TriggerCreateBody(
            kind: kind, cron_expression: schedule?.cronExpression, timezone: schedule?.timezone, label: label.nonEmpty)
        return try await post("/api/autopilots/\(autopilotID)/triggers", body: body)
    }

    /// Changes a schedule (`schedule`), the label, or switches the trigger on or off.
    public func updateAutopilotTrigger(
        autopilotID: String, triggerID: String, enabled: Bool? = nil, schedule: AutopilotSchedule? = nil, label: String? = nil
    ) async throws -> AutopilotTrigger {
        let body = TriggerUpdateBody(
            enabled: enabled, cron_expression: schedule?.cronExpression, timezone: schedule?.timezone, label: label)
        return try await patch("/api/autopilots/\(autopilotID)/triggers/\(triggerID)", body: body)
    }

    public func deleteAutopilotTrigger(autopilotID: String, triggerID: String) async throws {
        try await perform("DELETE", "/api/autopilots/\(autopilotID)/triggers/\(triggerID)")
    }

    /// Issues a new webhook URL; the old one stops working at once.
    public func rotateAutopilotWebhookToken(autopilotID: String, triggerID: String) async throws -> AutopilotTrigger {
        try await post("/api/autopilots/\(autopilotID)/triggers/\(triggerID)/rotate-webhook-token")
    }

    /// The next times a cron expression fires, computed by the server.
    /// Empty means it never fires; nil means the answer was unreadable.
    public func cronPreview(expression: String, timezone: String) async throws -> [Date]? {
        let response: CronPreviewResponse = try await get(
            "/api/autopilots/cron-preview",
            query: [URLQueryItem(name: "expr", value: expression), URLQueryItem(name: "tz", value: timezone)])
        return response.next_runs
    }
}

extension Optional where Wrapped == String {
    fileprivate var nonEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}
