import Foundation

// Models for editing an issue in place: custom properties, subscribers,
// label and search responses. Shapes follow `packages/core/types` in
// multica-ai/multica.

// MARK: - Custom properties

/// The type of a workspace-defined property. Open, because newer servers may
/// add types this build does not know; those render read-only.
public struct IssuePropertyType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let text: IssuePropertyType = "text"
    public static let number: IssuePropertyType = "number"
    public static let select: IssuePropertyType = "select"
    public static let multiSelect: IssuePropertyType = "multi_select"
    public static let date: IssuePropertyType = "date"
    public static let checkbox: IssuePropertyType = "checkbox"
    public static let url: IssuePropertyType = "url"
    public static let actor: IssuePropertyType = "actor"
    public static let multiActor: IssuePropertyType = "multi_actor"
    public static let multiText: IssuePropertyType = "multi_text"
    public static let multiURL: IssuePropertyType = "multi_url"

    public static let known: [IssuePropertyType] = [
        .text, .number, .select, .multiSelect, .date, .checkbox, .url, .actor, .multiActor, .multiText, .multiURL,
    ]

    public var isKnown: Bool { Self.known.contains(self) }
    public var isList: Bool { self == .multiText || self == .multiURL }
}

public struct IssuePropertyOption: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var color: String

    public init(id: String, name: String, color: String) {
        self.id = id
        self.name = name
        self.color = color
    }
}

/// A property definition from the workspace catalog (`GET /api/properties`).
public struct IssueProperty: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var type: IssuePropertyType
    public var description: String?
    public var options: [IssuePropertyOption]
    public var position: Double
    public var archived: Bool

    public init(
        id: String, name: String, type: IssuePropertyType, description: String? = nil, options: [IssuePropertyOption] = [],
        position: Double = 0, archived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.description = description
        self.options = options
        self.position = position
        self.archived = archived
    }

    enum CodingKeys: String, CodingKey {
        case id, name, type, description, config, position, archived
    }

    private struct Config: Codable {
        var options: [IssuePropertyOption]?
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        type = try c.decodeIfPresent(IssuePropertyType.self, forKey: .type) ?? "text"
        description = try c.decodeIfPresent(String.self, forKey: .description)
        options = (try? c.decodeIfPresent(Config.self, forKey: .config))?.options ?? []
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encode(Config(options: options), forKey: .config)
        try c.encode(position, forKey: .position)
        try c.encode(archived, forKey: .archived)
    }

    public func option(id: String) -> IssuePropertyOption? { options.first { $0.id == id } }
}

public struct IssuePropertyList: Codable, Sendable {
    public var properties: [IssueProperty]
}

/// Response of `PUT/DELETE /api/issues/{id}/properties/{propertyId}`: the whole bag after the write.
public struct IssuePropertiesResponse: Codable, Sendable {
    public var properties: [String: JSONValue]
}

/// Typed reads and writes of a property value. Values are stored by
/// definition ID: select holds an option ID, multi-select an array of them,
/// date a `YYYY-MM-DD` string, actor a `member:<user_id>` reference.
public enum IssuePropertyValue {
    public static func strings(_ value: JSONValue?) -> [String] {
        switch value {
        case .string(let string)?: string.isEmpty ? [] : [string]
        case .array(let items)?: items.compactMap { if case .string(let s) = $0 { s } else { nil } }
        default: []
        }
    }

    public static func string(_ value: JSONValue?) -> String? {
        if case .string(let string)? = value, !string.isEmpty { return string }
        if case .number? = value { return value?.stringValue }
        return nil
    }

    public static func number(_ value: JSONValue?) -> Double? {
        switch value {
        case .number(let number)?: number
        case .string(let string)?: Double(string)
        default: nil
        }
    }

    public static func bool(_ value: JSONValue?) -> Bool {
        if case .bool(let flag)? = value { return flag }
        return false
    }

    /// Member user IDs referenced by an actor value. Unknown kinds are skipped for display.
    public static func memberIDs(_ value: JSONValue?) -> [String] {
        strings(value).compactMap { ref in
            let parts = ref.split(separator: ":", maxSplits: 1)
            return parts.count == 2 && parts[0] == "member" ? String(parts[1]) : nil
        }
    }

    /// True when an actor value holds a reference this build can't render.
    /// Editors must not offer to "fill in" such a value: they would overwrite
    /// something the user was never shown.
    public static func hasUnknownActor(_ value: JSONValue?) -> Bool {
        strings(value).count != memberIDs(value).count
    }

    /// Toggles a member in a multi-actor value, keeping references of kinds
    /// this build doesn't know in place.
    public static func toggling(member userID: String, in value: JSONValue?) -> [String] {
        let ref = "member:\(userID)"
        var refs = strings(value)
        if let index = refs.firstIndex(of: ref) { refs.remove(at: index) } else { refs.append(ref) }
        return refs
    }

    /// Toggles an option in a multi-select value, keeping the catalog's option order.
    public static func toggling(option optionID: String, in value: JSONValue?, catalog: [IssuePropertyOption]) -> [String] {
        var selected = Set(strings(value))
        if selected.contains(optionID) { selected.remove(optionID) } else { selected.insert(optionID) }
        let ordered = catalog.map(\.id).filter(selected.contains)
        // Keep IDs the catalog no longer lists rather than dropping them silently.
        return ordered + strings(value).filter { selected.contains($0) && !ordered.contains($0) }
    }
}

// MARK: - Subscribers

public struct IssueSubscriber: Codable, Hashable, Sendable {
    public var issueID: String
    public var userType: ActorType
    public var userID: String
    public var reason: String?

    public init(issueID: String, userType: ActorType, userID: String, reason: String? = nil) {
        self.issueID = issueID
        self.userType = userType
        self.userID = userID
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey {
        case reason
        case issueID = "issue_id"
        case userType = "user_type"
        case userID = "user_id"
    }
}

// MARK: - Responses

public struct IssueLabelsResponse: Codable, Sendable {
    public var labels: [IssueLabel]
}

public struct ChildIssueList: Codable, Sendable {
    public var issues: [Issue]
}

/// `GET /api/issues/search` returns issues with match fields; only the issue part is read.
public struct IssueSearchResponse: Codable, Sendable {
    public var issues: [Issue]
}

/// Body of `PUT /api/comments/{id}`.
public struct UpdateCommentRequest: Encodable, Sendable {
    public var content: String
    public var attachmentIDs: [String]?

    public init(content: String, attachmentIDs: [String]? = nil) {
        self.content = content
        self.attachmentIDs = attachmentIDs
    }

    enum CodingKeys: String, CodingKey {
        case content
        case attachmentIDs = "attachment_ids"
    }
}
