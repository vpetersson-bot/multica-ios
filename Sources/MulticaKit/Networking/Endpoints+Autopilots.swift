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
        /// Webhooks only; left out to accept every event.
        var event_filters: [WebhookEventFilter]?
    }

    /// `event_filters`: nil leaves them, `[]` clears them, a list replaces them.
    private struct TriggerUpdateBody: Encodable, Sendable {
        var enabled: Bool?
        var cron_expression: String?
        var timezone: String?
        var label: String?
        var event_filters: [WebhookEventFilter]?
    }

    private struct SubscribersBody: Encodable, Sendable {
        var subscribers: [AutopilotSubscriberInput]
    }

    private struct AutopilotSubscriberInput: Encodable, Sendable {
        var user_type = "member"
        var user_id: String
    }

    private struct CollaboratorBody: Encodable, Sendable {
        var user_id: String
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
        autopilotID: String, kind: AutopilotTriggerKind, schedule: AutopilotSchedule? = nil, label: String? = nil,
        eventFilters: [WebhookEventFilter] = []
    ) async throws -> AutopilotTrigger {
        let body = TriggerCreateBody(
            kind: kind, cron_expression: schedule?.cronExpression, timezone: schedule?.timezone, label: label.nonEmpty,
            event_filters: eventFilters.isEmpty ? nil : eventFilters)
        return try await post("/api/autopilots/\(autopilotID)/triggers", body: body)
    }

    /// Changes a schedule (`schedule`), the label, a webhook's event filters
    /// (sent whole; empty accepts every event), or switches the trigger on or off.
    public func updateAutopilotTrigger(
        autopilotID: String, triggerID: String, enabled: Bool? = nil, schedule: AutopilotSchedule? = nil, label: String? = nil,
        eventFilters: [WebhookEventFilter]? = nil
    ) async throws -> AutopilotTrigger {
        let body = TriggerUpdateBody(
            enabled: enabled, cron_expression: schedule?.cronExpression, timezone: schedule?.timezone, label: label,
            event_filters: eventFilters)
        return try await patch("/api/autopilots/\(autopilotID)/triggers/\(triggerID)", body: body)
    }

    // MARK: Subscribers and access

    /// Replaces the members auto-subscribed to the issues it files. The
    /// server takes the whole list on every write.
    public func setAutopilotSubscribers(id: String, userIDs: [String]) async throws -> Autopilot {
        try await patch(
            "/api/autopilots/\(id)", body: SubscribersBody(subscribers: userIDs.map { AutopilotSubscriberInput(user_id: $0) }))
    }

    /// Lets a member edit and run the autopilot. Answers the updated list.
    public func grantAutopilotAccess(id: String, userID: String) async throws -> [AutopilotCollaborator] {
        let list: AutopilotCollaboratorList = try await post(
            "/api/autopilots/\(id)/collaborators", body: CollaboratorBody(user_id: userID))
        return list.collaborators
    }

    public func revokeAutopilotAccess(id: String, userID: String) async throws -> [AutopilotCollaborator] {
        let request = try makeRequest(method: "DELETE", path: "/api/autopilots/\(id)/collaborators/\(userID)", query: [], body: nil)
        let list: AutopilotCollaboratorList = try await execute(request)
        return list.collaborators
    }

    // MARK: Webhook deliveries

    /// Recent deliveries, newest first, without bodies or headers.
    public func autopilotDeliveries(id: String, limit: Int = 50, offset: Int = 0) async throws -> WebhookDeliveryList {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if offset > 0 { query.append(URLQueryItem(name: "offset", value: String(offset))) }
        return try await get("/api/autopilots/\(id)/deliveries", query: query)
    }

    /// One delivery with its raw body, headers and response body.
    public func autopilotDelivery(autopilotID: String, deliveryID: String) async throws -> WebhookDelivery {
        try await get("/api/autopilots/\(autopilotID)/deliveries/\(deliveryID)")
    }

    /// Queues the delivery's body again as a new delivery. Each tap sends a
    /// fresh idempotency key, so a retried request doesn't queue twice.
    public func replayAutopilotDelivery(autopilotID: String, deliveryID: String) async throws -> WebhookDelivery {
        var request = try makeRequest(
            method: "POST", path: "/api/autopilots/\(autopilotID)/deliveries/\(deliveryID)/replay", query: [], body: nil)
        request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "Idempotency-Key")
        return try await execute(request)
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
