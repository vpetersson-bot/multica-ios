import Foundation
import Observation

/// Who may bind agents to one runtime. The owner changes it; restricting
/// access teammates are using goes through a reviewed plan, as on the web.
@MainActor
@Observable
public final class RuntimeAccessStore {
    public private(set) var runtime: AgentRuntime
    public private(set) var isSaving = false
    public private(set) var mutationError: String?
    /// A restriction waiting for the owner to confirm what it revokes.
    public private(set) var pendingRevocation: RuntimeAccessRevocationPlan?
    /// Set when the plan changed while the owner was reviewing it.
    public private(set) var planChanged = false

    private var pendingRequest: RuntimeAccessRequest?
    private let api: APIClient
    private let onUpdate: @MainActor (AgentRuntime) -> Void

    public init(api: APIClient, runtime: AgentRuntime, onUpdate: @escaping @MainActor (AgentRuntime) -> Void = { _ in }) {
        self.api = api
        self.runtime = runtime
        self.onUpdate = onUpdate
    }

    public var scope: RuntimeAccessScope { RuntimeAccessScope(runtime) }

    /// Takes a newer copy of the runtime, e.g. after a realtime refresh.
    public func sync(_ runtime: AgentRuntime) {
        guard !isSaving, runtime.id == self.runtime.id else { return }
        self.runtime = runtime
    }

    /// Shows the new access at once and rolls back if the server refuses or
    /// asks for confirmation first.
    public func setAccess(_ scope: RuntimeAccessScope, members: [String] = []) async {
        let request = RuntimeAccessRequest(scope: scope, sharedWith: members.filter { $0 != runtime.ownerID })
        if scope == .members, request.sharedWith.isEmpty {
            mutationError = localized("Choose at least one member to share with.")
            return
        }
        let previous = runtime
        runtime.visibility = request.visibility
        runtime.sharedWith = request.sharedWith.sorted()
        isSaving = true
        defer { isSaving = false }
        do {
            switch try await api.updateRuntimeAccess(id: runtime.id, request) {
            case .updated(let updated):
                runtime = updated
                onUpdate(updated)
            case .needsConfirmation(let plan):
                runtime = previous
                pendingRequest = request
                pendingRevocation = plan
                planChanged = false
            }
        } catch {
            runtime = previous
            mutationError = error.userMessage
        }
    }

    /// Applies the reviewed restriction.
    @discardableResult
    public func confirmRevocation() async -> Bool {
        guard let plan = pendingRevocation, let request = pendingRequest else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            switch try await api.revokeRuntimeAccess(id: runtime.id, plan: plan, sharedWith: request.sharedWith) {
            case .updated(let updated):
                runtime = updated
                onUpdate(updated)
                cancelRevocation()
                return true
            case .needsConfirmation(let newPlan):
                pendingRevocation = newPlan
                planChanged = true
                return false
            }
        } catch {
            mutationError = error.userMessage
            cancelRevocation()
            return false
        }
    }

    public func cancelRevocation() {
        pendingRevocation = nil
        pendingRequest = nil
        planChanged = false
    }

    public func clearError() { mutationError = nil }
}
