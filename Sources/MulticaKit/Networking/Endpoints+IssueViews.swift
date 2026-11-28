import Foundation

extension APIClient {
    private struct SubscribedIssueIDs: Decodable, Sendable {
        var issueIDs: [String]

        enum CodingKeys: String, CodingKey {
            case issueIDs = "issue_ids"
        }
    }

    /// Every issue in the workspace the signed-in member subscribes to.
    public func subscribedIssueIDs() async throws -> [String] {
        let response: SubscribedIssueIDs = try await get("/api/issues/subscribed")
        return response.issueIDs
    }

    /// Agents with running tasks, each with the issues those tasks are on.
    public func workingAgents(type: WorkingAgentTaskType? = nil) async throws -> [WorkingAgent] {
        try await get("/api/working-agents", query: type.map { [URLQueryItem(name: "type", value: $0.rawValue)] } ?? [])
    }
}
