import Foundation
import Observation

@MainActor
@Observable
public final class AutopilotsStore {
    public private(set) var state: LoadState<[Autopilot]> = .idle
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    /// Active first, then paused; archived ones are hidden like on the web list.
    public var visibleAutopilots: [Autopilot] {
        (state.value ?? []).filter { $0.status != .archived }.sorted { lhs, rhs in
            if (lhs.status == .active) != (rhs.status == .active) { return lhs.status == .active }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.autopilots().autopilots)
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Pauses or resumes. The row flips immediately and reverts if the server refuses.
    public func setEnabled(_ enabled: Bool, for autopilot: Autopilot) async {
        let previous = state.value
        replace(autopilot.id) { $0.status = enabled ? .active : .paused }
        do {
            let updated = try await api.setAutopilotStatus(id: autopilot.id, enabled ? .active : .paused)
            replace(autopilot.id) { $0 = updated }
        } catch {
            if let previous { state = .loaded(previous) }
            mutationError = error.userMessage
        }
    }

    public func runNow(_ autopilot: Autopilot) async {
        do {
            try await api.triggerAutopilot(id: autopilot.id)
            await refresh()
        } catch {
            mutationError = error.userMessage
        }
    }

    public func clearError() { mutationError = nil }

    private func replace(_ id: String, _ transform: (inout Autopilot) -> Void) {
        guard var list = state.value, let index = list.firstIndex(where: { $0.id == id }) else { return }
        transform(&list[index])
        state = .loaded(list)
    }
}
