import Foundation
import Observation

public struct SearchResults: Sendable, Hashable {
    public var issues: [IssueSearchHit]
    public var projects: [ProjectSearchHit]

    public init(issues: [IssueSearchHit] = [], projects: [ProjectSearchHit] = []) {
        self.issues = issues
        self.projects = projects
    }

    public var isEmpty: Bool { issues.isEmpty && projects.isEmpty }
}

/// Global search across issues and projects, with recent searches kept on device per workspace.
@MainActor
@Observable
public final class SearchStore {
    public var text = ""
    public private(set) var state: LoadState<SearchResults> = .idle
    public private(set) var recentSearches: [String]

    public static let maxRecentSearches = 10

    private let api: APIClient
    private let defaults: UserDefaults
    private let recentsKey: String

    public init(api: APIClient, workspaceID: String, defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        self.recentsKey = "search.recent.\(workspaceID)"
        self.recentSearches = defaults.stringArray(forKey: recentsKey) ?? []
    }

    public var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Runs the search for the current text. Callers debounce typing.
    public func search() async {
        let query = trimmedText
        guard !query.isEmpty else {
            state = .idle
            return
        }
        state = .loading
        do {
            async let issues = api.searchIssueHits(query)
            async let projects = api.searchProjects(query)
            let results = SearchResults(issues: try await issues, projects: (try? await projects) ?? [])
            guard query == trimmedText else { return }
            state = .loaded(results)
        } catch is CancellationError {
        } catch {
            guard query == trimmedText else { return }
            state = .failed(error.userMessage)
        }
    }

    /// Remembers a search the person acted on, most recent first.
    public func remember(_ search: String? = nil) {
        let value = (search ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        recentSearches.insert(value, at: 0)
        recentSearches = Array(recentSearches.prefix(Self.maxRecentSearches))
        defaults.set(recentSearches, forKey: recentsKey)
    }

    public func removeRecent(_ search: String) {
        recentSearches.removeAll { $0 == search }
        defaults.set(recentSearches, forKey: recentsKey)
    }

    public func clearRecents() {
        recentSearches = []
        defaults.removeObject(forKey: recentsKey)
    }
}
