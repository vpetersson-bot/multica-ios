import Foundation

public struct WorkingAgentTaskType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let issue: WorkingAgentTaskType = "issue"
    public static let autopilot: WorkingAgentTaskType = "autopilot"
    public static let chat: WorkingAgentTaskType = "chat"
}

/// An agent that is running right now, from `GET /api/working-agents`.
public struct WorkingAgent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var avatarURL: String?
    public var runningTaskCount: Int
    /// Distinct issues the agent's running tasks are on.
    public var issueIDs: [String]

    public init(id: String, name: String, avatarURL: String? = nil, runningTaskCount: Int, issueIDs: [String]) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.runningTaskCount = runningTaskCount
        self.issueIDs = issueIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case avatarURL = "avatar_url"
        case runningTaskCount = "running_task_count"
        case issueIDs = "issue_ids"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL)
        runningTaskCount = try c.decodeIfPresent(Int.self, forKey: .runningTaskCount) ?? 0
        issueIDs = try c.decodeIfPresent([String].self, forKey: .issueIDs) ?? []
    }
}
