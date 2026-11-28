import Foundation

public struct PinnedItemType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let issue: PinnedItemType = "issue"
    public static let project: PinnedItemType = "project"
    public static let view: PinnedItemType = "view"
}

/// Something the signed-in member pinned to the top of Work. Pins carry only
/// the reference; titles come from the issue, project or view itself so they
/// stay current.
public struct PinnedItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var itemType: PinnedItemType
    public var itemID: String
    public var position: Double
    public var createdAt: Date?

    public init(id: String, itemType: PinnedItemType, itemID: String, position: Double, createdAt: Date? = nil) {
        self.id = id
        self.itemType = itemType
        self.itemID = itemID
        self.position = position
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, position
        case itemType = "item_type"
        case itemID = "item_id"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        itemType = try c.decode(PinnedItemType.self, forKey: .itemType)
        itemID = try c.decode(String.self, forKey: .itemID)
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}
