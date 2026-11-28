import Foundation

/// Who did something or owns something: a person, an agent, a squad, or the system.
public struct ActorType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let member: ActorType = "member"
    public static let agent: ActorType = "agent"
    public static let squad: ActorType = "squad"
    public static let system: ActorType = "system"
}

public struct ActorRef: Hashable, Sendable {
    public var type: ActorType
    public var id: String

    public init(type: ActorType, id: String) {
        self.type = type
        self.id = id
    }
}
