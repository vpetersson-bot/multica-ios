import Foundation
import Observation

/// Every private project in the workspace with who is in it, for a workspace
/// owner. An owner who is not a member cannot reach a private project from
/// anywhere else; joining adds them to its member list like anyone else, and
/// its members are told. The server refuses everyone but human owners.
@MainActor
@Observable
public final class PrivateProjectsStore {
    public private(set) var state: LoadState<[PrivateProjectOverview]> = .idle
    /// The project a join is in flight for.
    public private(set) var joiningID: String?
    public private(set) var lastError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var projects: [PrivateProjectOverview] { state.value ?? [] }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.privateProjects())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Joins and marks the row a member at once; returns the project to open, or nil on failure.
    @discardableResult
    public func join(_ project: PrivateProjectOverview) async -> Project? {
        guard joiningID == nil, !project.isMember else { return nil }
        joiningID = project.id
        defer { joiningID = nil }
        do {
            let joined = try await api.joinPrivateProject(id: project.id)
            if var list = state.value, let index = list.firstIndex(where: { $0.id == project.id }) {
                list[index].isMember = true
                state = .loaded(list)
            }
            lastError = nil
            // The member list now includes the owner.
            await refresh()
            return joined
        } catch is CancellationError {
            return nil
        } catch {
            lastError = error.userMessage
            return nil
        }
    }

    public func clearError() { lastError = nil }

    /// Projects created, deleted, made private or public, and member changes all change the list.
    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "project" else { return }
        await refresh()
    }
}
