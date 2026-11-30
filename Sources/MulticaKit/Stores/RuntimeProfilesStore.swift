import Foundation
import Observation

/// The workspace's custom runtimes. Everyone can read them; admins create,
/// edit and delete (the server's gate).
@MainActor
@Observable
public final class RuntimeProfilesStore {
    public private(set) var state: LoadState<[RuntimeProfile]> = .idle
    public private(set) var mutationError: String?
    public private(set) var isSaving = false

    private let api: APIClient
    public let workspaceID: String

    public init(api: APIClient, workspaceID: String) {
        self.api = api
        self.workspaceID = workspaceID
    }

    public var profiles: [RuntimeProfile] { (state.value ?? []).catalogOrdered() }

    public func profile(id: String?) -> RuntimeProfile? {
        guard let id else { return nil }
        return state.value?.first { $0.id == id }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.runtimeProfiles(workspaceID: workspaceID))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Creates a profile, or updates `editing`. Returns the saved profile, or nil
    /// with `mutationError` set.
    @discardableResult
    public func save(_ draft: RuntimeProfileDraft, editing: RuntimeProfile? = nil) async -> RuntimeProfile? {
        if let problem = draft.problem {
            mutationError = problem
            return nil
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved: RuntimeProfile
            if let editing, let body = draft.updateRequest(for: editing) {
                saved = try await api.updateRuntimeProfile(workspaceID: workspaceID, id: editing.id, body)
            } else if editing == nil, let body = draft.createRequest() {
                saved = try await api.createRuntimeProfile(workspaceID: workspaceID, body)
            } else {
                return nil
            }
            upsert(saved)
            return saved
        } catch {
            mutationError = Self.saveMessage(for: error)
            return nil
        }
    }

    /// Removes the profile at once and puts it back if the server refuses,
    /// typically because agents are still bound to its runtimes.
    public func delete(_ profile: RuntimeProfile) async -> Bool {
        guard let previous = state.value else { return false }
        state = .loaded(previous.filter { $0.id != profile.id })
        do {
            try await api.deleteRuntimeProfile(workspaceID: workspaceID, id: profile.id)
            return true
        } catch {
            if let list = state.value, !list.contains(where: { $0.id == profile.id }) {
                state = .loaded(list + [profile])
            }
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    /// Hands the last error to the screen that caused it, so only that screen shows it.
    public func takeError() -> String? {
        defer { mutationError = nil }
        return mutationError
    }

    /// Profile writes publish `daemon:register`, the same event runtimes refresh on.
    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "daemon" || event.domain == "runtime" { await refresh() }
    }

    func upsert(_ profile: RuntimeProfile) {
        var list = state.value ?? []
        if let index = list.firstIndex(where: { $0.id == profile.id }) {
            list[index] = profile
        } else {
            list.append(profile)
        }
        state = .loaded(list)
    }

    static func saveMessage(for error: any Error) -> String {
        // The server's unique-name refusal; machine conflicts keep their own message.
        if case APIError.http(409, let message) = error, message.contains("display_name") {
            return localized("A custom runtime with this name already exists. Choose another name.")
        }
        return error.userMessage
    }
}

extension RuntimeMachine {
    /// The local machines among these runtimes, which a custom runtime can be bound to.
    public static func machines(from runtimes: [AgentRuntime]) -> [RuntimeMachine] {
        machines(
            from: runtimes.map {
                RuntimeSummary(
                    id: $0.id, daemonID: $0.daemonID, name: $0.name, customName: $0.customName, runtimeMode: $0.runtimeMode,
                    status: $0.status, deviceInfo: $0.deviceInfo)
            })
    }
}
