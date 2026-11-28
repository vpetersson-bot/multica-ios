import Foundation
import Observation

/// One autopilot page: the autopilot, its triggers, run history,
/// subscribers and access list.
@MainActor
@Observable
public final class AutopilotDetailStore {
    public private(set) var autopilot: LoadState<Autopilot>
    public private(set) var triggers: [AutopilotTrigger] = []
    /// Members granted edit and run access, beyond those who always have it.
    public private(set) var collaborators: [AutopilotCollaborator] = []
    /// False until a detail answer carries the access list (older servers don't).
    public private(set) var accessListSupported = false
    public private(set) var isChangingAccess = false
    public private(set) var runs: [AutopilotRun] = []
    public private(set) var runsLoaded = false
    public private(set) var isRunning = false
    /// Set once the autopilot is deleted, here or elsewhere.
    public private(set) var isDeleted = false
    public private(set) var mutationError: String?
    /// What the last Run Now did, for a short confirmation.
    public private(set) var lastManualRun: AutopilotRun?

    public let autopilotID: String
    private let api: APIClient
    private let onChange: @MainActor (Autopilot?) -> Void
    private var triggersLoaded = false

    /// - Parameter onChange: told about every saved change (nil once deleted),
    ///   so the list can update without a refetch.
    public init(
        api: APIClient, autopilotID: String, initial: Autopilot? = nil, onChange: @escaping @MainActor (Autopilot?) -> Void = { _ in }
    ) {
        self.api = api
        self.autopilotID = autopilotID
        self.autopilot = initial.map { .loaded($0) } ?? .idle
        self.onChange = onChange
    }

    public var canWrite: Bool { autopilot.value?.isWritable ?? false }
    public var canRunNow: Bool { canWrite && autopilot.value?.status == .active && !isRunning }
    /// Grant and revoke access: narrower than write.
    public var canManageAccess: Bool { autopilot.value?.canChangeAccess ?? false }
    /// Whether there are webhook deliveries to show.
    public var hasWebhook: Bool { triggers.contains { $0.kind == .webhook } }
    public var subscriberIDs: [String] { autopilot.value?.subscriberIDs ?? [] }
    public func isSubscribed(_ userID: String) -> Bool { subscriberIDs.contains(userID) }

    // MARK: Loading

    public func refresh() async {
        if autopilot.value == nil { autopilot = .loading }
        async let runs: Void = refreshRuns()
        do {
            let detail = try await api.autopilot(id: autopilotID)
            triggers = detail.triggers.sorted { $0.createdAt < $1.createdAt }
            triggersLoaded = true
            if let collaborators = detail.collaborators {
                self.collaborators = collaborators
                accessListSupported = true
            }
            // The detail omits list-only fields; keep or derive them.
            autopilot = .loaded(merged(detail.autopilot))
        } catch is CancellationError {
        } catch APIError.http(status: 404, _) {
            isDeleted = true
        } catch {
            if autopilot.value == nil { autopilot = .failed(error.userMessage) }
        }
        await runs
    }

    public func refreshRuns() async {
        guard let list = try? await api.autopilotRuns(id: autopilotID) else { return }
        runs = list.runs.sorted { $0.triggeredAt > $1.triggeredAt }
        runsLoaded = true
    }

    /// `autopilot:*` events about this autopilot refresh the page.
    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "autopilot", Self.autopilotID(in: event) == autopilotID else { return }
        if event.type == "autopilot:deleted" {
            isDeleted = true
            return
        }
        if event.type.hasPrefix("autopilot:run") {
            await refreshRuns()
        } else {
            await refresh()
        }
    }

    static func autopilotID(in event: RealtimeEvent) -> String? {
        guard case .object(let payload)? = event.payload else { return nil }
        if let id = payload["autopilot_id"]?.stringValue { return id }
        if case .object(let autopilot)? = payload["autopilot"] { return autopilot["id"]?.stringValue }
        return payload["id"]?.stringValue
    }

    // MARK: Autopilot writes

    public func setEnabled(_ enabled: Bool) async {
        guard let current = autopilot.value else { return }
        autopilot = .loaded(with(current) { $0.status = enabled ? .active : .paused })
        do {
            let updated = try await api.setAutopilotStatus(id: autopilotID, enabled ? .active : .paused)
            publish(merged(updated))
        } catch {
            autopilot = .loaded(current)
            mutationError = error.userMessage
        }
    }

    @discardableResult
    public func save(_ draft: AutopilotDraft) async -> Bool {
        do {
            publish(merged(try await api.updateAutopilot(id: autopilotID, draft)))
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    @discardableResult
    public func delete() async -> Bool {
        do {
            try await api.deleteAutopilot(id: autopilotID)
            isDeleted = true
            onChange(nil)
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Run Now. A run the server answers as skipped or failed is reported
    /// with its reason rather than as success.
    public func runNow() async {
        guard canRunNow else { return }
        isRunning = true
        defer { isRunning = false }
        do {
            let run = try await api.triggerAutopilot(id: autopilotID)
            lastManualRun = run
            if let run, run.status == .failed || run.status == .skipped {
                mutationError = run.failureReason ?? localized("The run didn't start.")
            }
            if let run, !runs.contains(where: { $0.id == run.id }) { runs.insert(run, at: 0) }
            await refreshRuns()
        } catch APIError.http(status: 429, let message) {
            mutationError = message
        } catch {
            mutationError = error.userMessage
        }
    }

    // MARK: Subscribers

    /// Replaces the subscriber list at once; reverts if the server refuses.
    public func setSubscribers(_ userIDs: [String]) async {
        guard let current = autopilot.value else { return }
        var unique: [String] = []
        for id in userIDs where !unique.contains(id) { unique.append(id) }
        guard unique != current.subscriberIDs else { return }
        let previous = current.subscribers
        autopilot = .loaded(with(current) { $0.subscribers = unique.map { AutopilotSubscriber(userID: $0) } })
        do {
            publish(merged(try await api.setAutopilotSubscribers(id: autopilotID, userIDs: unique)))
        } catch {
            if let now = autopilot.value { autopilot = .loaded(with(now) { $0.subscribers = previous }) }
            mutationError = error.userMessage
        }
    }

    public func addSubscriber(_ userID: String) async {
        await setSubscribers(subscriberIDs + [userID])
    }

    public func removeSubscriber(_ userID: String) async {
        await setSubscribers(subscriberIDs.filter { $0 != userID })
    }

    // MARK: Access

    /// Grants edit and run access; shown at once, reverted on refusal.
    public func grantAccess(to userID: String) async {
        guard canManageAccess, !collaborators.contains(where: { $0.userID == userID }) else { return }
        let previous = collaborators
        collaborators.append(AutopilotCollaborator(userID: userID, createdAt: .now))
        isChangingAccess = true
        defer { isChangingAccess = false }
        do {
            collaborators = try await api.grantAutopilotAccess(id: autopilotID, userID: userID)
        } catch {
            collaborators = previous
            mutationError = error.userMessage
        }
    }

    public func revokeAccess(from userID: String) async {
        guard canManageAccess else { return }
        let previous = collaborators
        collaborators.removeAll { $0.userID == userID }
        isChangingAccess = true
        defer { isChangingAccess = false }
        do {
            collaborators = try await api.revokeAutopilotAccess(id: autopilotID, userID: userID)
        } catch {
            collaborators = previous
            mutationError = error.userMessage
        }
    }

    // MARK: Triggers

    @discardableResult
    public func addSchedule(_ schedule: AutopilotSchedule, label: String? = nil) async -> Bool {
        await addTrigger(kind: .schedule, schedule: schedule, label: label)
    }

    @discardableResult
    public func addWebhook(label: String? = nil, eventFilters: [WebhookEventFilter] = []) async -> Bool {
        await addTrigger(kind: .webhook, schedule: nil, label: label, eventFilters: eventFilters)
    }

    private func addTrigger(
        kind: AutopilotTriggerKind, schedule: AutopilotSchedule?, label: String?, eventFilters: [WebhookEventFilter] = []
    ) async -> Bool {
        do {
            let trigger = try await api.createAutopilotTrigger(
                autopilotID: autopilotID, kind: kind, schedule: schedule, label: label, eventFilters: eventFilters)
            triggers.append(trigger)
            await refreshAutopilotOnly()
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Saves a schedule, label or event filter edit. `label` nil leaves it
    /// unchanged and empty clears it; `eventFilters` nil leaves them and
    /// empty accepts every event.
    @discardableResult
    public func updateTrigger(
        _ trigger: AutopilotTrigger, schedule: AutopilotSchedule?, label: String?, eventFilters: [WebhookEventFilter]? = nil
    ) async -> Bool {
        do {
            let updated = try await api.updateAutopilotTrigger(
                autopilotID: autopilotID, triggerID: trigger.id, schedule: schedule, label: label, eventFilters: eventFilters)
            replaceTrigger(updated)
            await refreshAutopilotOnly()
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Flips at once; reverts if the server refuses.
    public func setTriggerEnabled(_ enabled: Bool, _ trigger: AutopilotTrigger) async {
        var optimistic = trigger
        optimistic.enabled = enabled
        replaceTrigger(optimistic)
        do {
            replaceTrigger(try await api.updateAutopilotTrigger(autopilotID: autopilotID, triggerID: trigger.id, enabled: enabled))
            await refreshAutopilotOnly()
        } catch {
            replaceTrigger(trigger)
            mutationError = error.userMessage
        }
    }

    public func deleteTrigger(_ trigger: AutopilotTrigger) async {
        let previous = triggers
        triggers.removeAll { $0.id == trigger.id }
        do {
            try await api.deleteAutopilotTrigger(autopilotID: autopilotID, triggerID: trigger.id)
            await refreshAutopilotOnly()
        } catch {
            triggers = previous
            mutationError = error.userMessage
        }
    }

    public func rotateWebhook(_ trigger: AutopilotTrigger) async {
        do {
            replaceTrigger(try await api.rotateAutopilotWebhookToken(autopilotID: autopilotID, triggerID: trigger.id))
        } catch {
            mutationError = error.userMessage
        }
    }

    /// The server's next fire times for a schedule; nil while unknown or invalid.
    public func preview(_ schedule: AutopilotSchedule) async -> [Date]? {
        guard schedule.isValid else { return nil }
        return try? await api.cronPreview(expression: schedule.cronExpression, timezone: schedule.timezone)
    }

    public func clearError() { mutationError = nil }

    // MARK: Helpers

    private func refreshAutopilotOnly() async {
        guard let detail = try? await api.autopilot(id: autopilotID) else { return }
        publish(merged(detail.autopilot))
    }

    private func publish(_ updated: Autopilot) {
        autopilot = .loaded(updated)
        onChange(updated)
    }

    /// Keeps list-only fields (trigger kinds, next run, last status) and
    /// `can_write` when a detail or write response leaves them out.
    private func merged(_ incoming: Autopilot) -> Autopilot {
        let current = autopilot.value ?? incoming
        var result = incoming
        if triggersLoaded {
            // The list shows enabled triggers only.
            var kinds: [String] = []
            for trigger in triggers where trigger.enabled && !kinds.contains(trigger.kind.rawValue) {
                kinds.append(trigger.kind.rawValue)
            }
            result.triggerKinds = kinds
        } else if result.triggerKinds.isEmpty {
            result.triggerKinds = current.triggerKinds
        }
        if result.nextRunAt == nil { result.nextRunAt = current.nextRunAt }
        if result.lastRunStatus == nil { result.lastRunStatus = current.lastRunStatus }
        if result.canWrite == nil { result.canWrite = current.canWrite }
        if result.canManageAccess == nil { result.canManageAccess = current.canManageAccess }
        if result.subscribers == nil { result.subscribers = current.subscribers }
        return result
    }

    private func replaceTrigger(_ trigger: AutopilotTrigger) {
        if let index = triggers.firstIndex(where: { $0.id == trigger.id }) {
            triggers[index] = trigger
        } else {
            triggers.append(trigger)
        }
    }

    private func with(_ value: Autopilot, _ transform: (inout Autopilot) -> Void) -> Autopilot {
        var copy = value
        transform(&copy)
        return copy
    }
}
