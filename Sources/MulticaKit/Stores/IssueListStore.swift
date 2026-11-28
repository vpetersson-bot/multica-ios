import Foundation
import Observation

public struct IssueSection: Identifiable, Sendable, Hashable {
    public var status: IssueStatusDefinition
    public var issues: [Issue]
    public var id: String { status.key.rawValue }
}

public enum IssueGrouping {
    /// Groups issues into one section per status in board order, dropping
    /// empty sections; issues with unknown statuses still get a section.
    public static func byStatus(_ issues: [Issue], statuses: [IssueStatusDefinition]) -> [IssueSection] {
        var buckets: [IssueStatus: [Issue]] = [:]
        for issue in issues { buckets[issue.status, default: []].append(issue) }
        var sections: [IssueSection] = statuses.compactMap { definition in
            guard let issues = buckets.removeValue(forKey: definition.key), !issues.isEmpty else { return nil }
            return IssueSection(status: definition, issues: sort(issues))
        }
        for (status, issues) in buckets.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            sections.append(IssueSection(status: .builtIn(status), issues: sort(issues)))
        }
        return sections
    }

    /// Priority first, then most recently updated.
    static func sort(_ issues: [Issue]) -> [Issue] {
        issues.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            return lhs.updatedAt > rhs.updatedAt
        }
    }
}

/// Any filtered issue list: My Issues scopes, a project's issues, search.
@MainActor
@Observable
public final class IssueListStore {
    public private(set) var state: LoadState<[Issue]> = .idle
    public var query: IssueQuery
    public var hideClosed = true

    private let api: APIClient
    private let load: @Sendable (APIClient, IssueQuery) async throws -> [Issue]
    private let membershipEvents: Set<String>

    public init(api: APIClient, query: IssueQuery) {
        self.api = api
        self.query = query
        self.load = { try await $0.issues($1).issues }
        self.membershipEvents = []
    }

    /// One of the built-in Work views, as seen by `userID`.
    public init(api: APIClient, view: BuiltinIssueView, userID: String, query: IssueQuery = IssueQuery()) {
        self.api = api
        self.query = query
        self.load = { try await view.issues(api: $0, userID: userID, query: $1) }
        self.membershipEvents = view.membershipEvents
    }

    public func sections(statuses: [IssueStatusDefinition]) -> [IssueSection] {
        let issues = (state.value ?? []).filter { issue in
            guard hideClosed else { return true }
            let category = issue.statusCategory ?? statuses.first { $0.key == issue.status }?.category ?? .started
            return category.isOpen
        }
        return IssueGrouping.byStatus(issues, statuses: statuses)
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            var query = self.query
            query.limit = query.limit ?? 200
            state = .loaded(try await load(api, query))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Patches an issue in place when the payload carries it; membership
    /// changes (new issue, reassignment) refetch because the filter is server-side.
    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "issue:updated":
            if let issue = event.decodePayload(Issue.self, at: "issue"), var issues = state.value,
                let index = issues.firstIndex(where: { $0.id == issue.id }),
                issues[index].assigneeID == issue.assigneeID
            {
                issues[index] = issue
                state = .loaded(issues)
            } else {
                await refresh()
            }
        case "issue:deleted":
            if let id = event.payload?["issue_id"]?.stringValue ?? event.payload?["id"]?.stringValue, var issues = state.value {
                issues.removeAll { $0.id == id }
                state = .loaded(issues)
            } else {
                await refresh()
            }
        case "issue:created", "issue_labels:changed":
            await refresh()
        case let type where membershipEvents.contains(type):
            await refresh()
        default:
            break
        }
    }

    public func replace(_ issue: Issue) {
        guard var issues = state.value, let index = issues.firstIndex(where: { $0.id == issue.id }) else { return }
        issues[index] = issue
        state = .loaded(issues)
    }
}
