import Foundation

public struct IssueLabel: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var description: String?
    public var color: String

    public init(id: String, name: String, description: String? = nil, color: String) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
    }
}

public struct LabelList: Codable, Sendable {
    public var labels: [IssueLabel]
}
