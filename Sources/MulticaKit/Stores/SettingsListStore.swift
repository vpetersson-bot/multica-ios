import Foundation
import Observation

/// A settings list the screen loads, edits and keeps in step with the server:
/// labels, statuses, tokens, MCP servers and the like.
///
/// Every write goes to the server first and the list is updated from its
/// answer, so the screen never shows a row the server refused. A failed write
/// leaves the list as it was and sets `mutationError`.
@MainActor
@Observable
public final class SettingsListStore<Item: Identifiable & Sendable & Equatable> where Item.ID: Sendable {
    public private(set) var state: LoadState<[Item]> = .idle
    public private(set) var mutationError: String?
    public private(set) var isMutating = false

    private let load: @Sendable () async throws -> [Item]
    private let order: ([Item]) -> [Item]

    public init(order: @escaping ([Item]) -> [Item] = { $0 }, load: @escaping @Sendable () async throws -> [Item]) {
        self.load = load
        self.order = order
    }

    public var items: [Item] { state.value ?? [] }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(order(try await load()))
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    /// Runs a write that answers with a new or changed row and puts that row in the list.
    @discardableResult
    public func upsert(_ write: () async throws -> Item) async -> Item? {
        await mutate {
            let item = try await write()
            var list = items
            if let index = list.firstIndex(where: { $0.id == item.id }) {
                list[index] = item
            } else {
                list.append(item)
            }
            state = .loaded(order(list))
            return item
        }
    }

    /// Runs a delete and drops the row once the server agrees.
    @discardableResult
    public func remove(_ id: Item.ID, _ write: () async throws -> Void) async -> Bool {
        await mutate {
            try await write()
            state = .loaded(items.filter { $0.id != id })
            return true
        } ?? false
    }

    /// Runs a write whose effect is easiest to read back by reloading the list.
    @discardableResult
    public func perform(_ write: () async throws -> Void) async -> Bool {
        await mutate {
            try await write()
            state = .loaded(order(try await load()))
            return true
        } ?? false
    }

    /// Replaces the list locally, for optimistic reorders. Pass the previous
    /// list back on failure.
    public func replaceLocally(_ list: [Item]) { state = .loaded(list) }

    public func reportError(_ error: any Error) { mutationError = error.userMessage }
    public func clearError() { mutationError = nil }

    private func mutate<T>(_ body: () async throws -> T) async -> T? {
        isMutating = true
        defer { isMutating = false }
        do {
            return try await body()
        } catch is CancellationError {
            return nil
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }
}
