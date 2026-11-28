import Foundation

extension BuiltinIssueView {
    /// The fixed condition each built-in applies on top of All Issues, as the
    /// web app defines them. The server evaluates it, so membership and counts
    /// match the web exactly.
    public var baseFilters: IssueFilters {
        var filters = IssueFilters()
        switch self {
        case .allIssues: break
        // Assigned to the viewer or to an agent they own.
        case .myWork: filters.relations = [.assigned, .myAgents]
        // An agent is running on it right now.
        case .working: filters.agentRunning = true
        case .subscribed: filters.relations = [.subscribed]
        }
        return filters
    }
}
