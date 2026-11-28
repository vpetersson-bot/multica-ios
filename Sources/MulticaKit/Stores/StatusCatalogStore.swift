import Foundation
import Observation

/// The workspace's issue statuses for the Workflows page: create, edit,
/// archive and reorder within a category.
@MainActor
@Observable
public final class StatusCatalogStore {
    public let list: SettingsListStore<IssueStatusDefinition>
    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
        self.list = SettingsListStore(order: { $0.sorted { $0.position < $1.position } }) { try await api.allIssueStatuses() }
    }

    public var grouped: [(IssueStatusCategory, [IssueStatusDefinition])] { IssueStatusDefinition.grouped(list.items) }
    public var archived: [IssueStatusDefinition] { list.items.filter { $0.archivedAt != nil } }

    public func refresh() async { await list.refresh() }

    @discardableResult
    public func create(_ body: CreateIssueStatusRequest) async -> IssueStatusDefinition? {
        await list.upsert { try await api.createIssueStatus(body) }
    }

    @discardableResult
    public func update(_ status: IssueStatusDefinition, _ body: UpdateIssueStatusRequest) async -> IssueStatusDefinition? {
        await list.upsert { try await api.updateIssueStatus(id: status.id, body) }
    }

    @discardableResult
    public func archive(_ status: IssueStatusDefinition) async -> Bool {
        await list.upsert { try await api.archiveIssueStatus(id: status.id) } != nil
    }

    /// Moves rows within one category. The list reorders at once and goes
    /// back if the server refuses.
    public func move(in category: IssueStatusCategory, from source: IndexSet, to destination: Int) async {
        guard let rows = grouped.first(where: { $0.0 == category })?.1 else { return }
        var ids = rows.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        guard ids != rows.map(\.id) else { return }
        let previous = list.items
        list.replaceLocally(Self.applying(order: ids, to: previous))
        do {
            try await api.reorderIssueStatuses(category: category, ids: ids)
        } catch {
            list.replaceLocally(previous)
            list.reportError(error)
        }
    }

    /// Gives the rows named in `order` consecutive positions in that order,
    /// leaving every other status alone.
    nonisolated static func applying(order ids: [String], to statuses: [IssueStatusDefinition]) -> [IssueStatusDefinition] {
        let positions = ids.compactMap { id in statuses.first { $0.id == id }?.position }.sorted()
        guard positions.count == ids.count else { return statuses }
        var result = statuses
        for (index, id) in ids.enumerated() {
            if let row = result.firstIndex(where: { $0.id == id }) { result[row].position = positions[index] }
        }
        return result.sorted { $0.position < $1.position }
    }
}

extension Array {
    /// `MutableCollection.move(fromOffsets:toOffset:)` without SwiftUI, for Linux builds.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { self[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { remove(at: index) }
        insert(contentsOf: moving, at: Swift.max(0, Swift.min(count, destination - before)))
    }
}
