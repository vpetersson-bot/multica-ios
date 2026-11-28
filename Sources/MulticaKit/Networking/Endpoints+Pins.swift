import Foundation

extension APIClient {
    private struct CreatePinBody: Encodable, Sendable {
        var item_type: PinnedItemType
        var item_id: String
    }

    private struct ReorderBody: Encodable, Sendable {
        struct Item: Encodable, Sendable {
            var id: String
            var position: Double
        }
        var items: [Item]
    }

    /// The viewer's pins. `include=view` declares that this client understands view pins;
    /// without it the server withholds them.
    public func pins() async throws -> [PinnedItem] {
        try await get("/api/pins", query: [URLQueryItem(name: "include", value: "view")])
    }

    public func createPin(type: PinnedItemType, itemID: String) async throws -> PinnedItem {
        try await post("/api/pins", body: CreatePinBody(item_type: type, item_id: itemID))
    }

    public func deletePin(type: PinnedItemType, itemID: String) async throws {
        try await perform("DELETE", "/api/pins/\(type.rawValue)/\(itemID)")
    }

    public func reorderPins(_ pins: [PinnedItem]) async throws {
        try await perform(
            "PUT", "/api/pins/reorder", body: ReorderBody(items: pins.map { ReorderBody.Item(id: $0.id, position: $0.position) }))
    }
}
