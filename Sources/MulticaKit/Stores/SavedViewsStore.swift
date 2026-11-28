import Foundation
import Observation

/// The workspace's saved issue views, shared with the web app.
@MainActor
@Observable
public final class SavedViewsStore {
    public private(set) var views: [SavedIssueView] = []
    public private(set) var lastError: String?

    private let api: APIClient
    private let userID: String

    public init(api: APIClient, userID: String) {
        self.api = api
        self.userID = userID
    }

    /// Own views first, then shared ones, each alphabetically.
    public var sortedViews: [SavedIssueView] {
        views.sorted { lhs, rhs in
            let lhsOwn = lhs.ownerID == userID
            let rhsOwn = rhs.ownerID == userID
            if lhsOwn != rhsOwn { return lhsOwn }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func view(id: String) -> SavedIssueView? { views.first { $0.id == id } }

    /// Only the owner can change or delete a view.
    public func canEdit(_ view: SavedIssueView) -> Bool { view.ownerID == userID }

    public func refresh() async {
        do {
            views = try await api.savedIssueViews()
            lastError = nil
        } catch is CancellationError {
        } catch {
            lastError = error.userMessage
        }
    }

    public func create(name: String, visibility: IssueViewVisibility, filters: IssueFilters, display: IssueDisplay) async throws
        -> SavedIssueView
    {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let view = try await api.createSavedIssueView(
            CreateIssueViewRequest(name: trimmed, visibility: visibility, filters: filters, display: display))
        views.removeAll { $0.id == view.id }
        views.append(view)
        return view
    }

    /// Saves new settings onto a view, preserving the parts of its definition this client doesn't edit.
    @discardableResult
    public func update(
        _ view: SavedIssueView, name: String? = nil, visibility: IssueViewVisibility? = nil, filters: IssueFilters? = nil,
        display: IssueDisplay? = nil
    ) async throws -> SavedIssueView {
        let body = UpdateIssueViewRequest(
            expectedRevision: view.revision,
            name: name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
            visibility: visibility,
            query: filters.map { $0.viewQuery(merging: view.query) },
            display: display.map { $0.viewDisplay(merging: view.display) })
        let updated = try await api.updateSavedIssueView(id: view.id, body)
        if let index = views.firstIndex(where: { $0.id == updated.id }) { views[index] = updated } else { views.append(updated) }
        return updated
    }

    public func delete(_ view: SavedIssueView) async throws {
        try await api.deleteSavedIssueView(id: view.id)
        views.removeAll { $0.id == view.id }
    }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "issue_view" { await refresh() }
    }
}
