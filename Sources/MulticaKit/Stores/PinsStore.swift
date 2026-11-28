import Foundation
import Observation

/// The viewer's pinned issues, projects and views, in their saved order.
@MainActor
@Observable
public final class PinsStore {
    public private(set) var pins: [PinnedItem] = []
    /// Pinned issues, fetched by ID so titles and statuses stay current.
    public private(set) var issues: [String: Issue] = [:]
    public private(set) var lastError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var sortedPins: [PinnedItem] { pins.sorted { $0.position < $1.position } }

    public func isPinned(_ type: PinnedItemType, _ id: String) -> Bool {
        pins.contains { $0.itemType == type && $0.itemID == id }
    }

    public func refresh() async {
        do {
            pins = try await api.pins()
            lastError = nil
            await loadIssues()
        } catch is CancellationError {
        } catch {
            lastError = error.userMessage
        }
    }

    public func toggle(_ type: PinnedItemType, _ id: String) async {
        if isPinned(type, id) { await unpin(type, id) } else { await pin(type, id) }
    }

    public func pin(_ type: PinnedItemType, _ id: String) async {
        guard !isPinned(type, id) else { return }
        let placeholder = PinnedItem(
            id: "pending-\(type.rawValue)-\(id)", itemType: type, itemID: id, position: (pins.map(\.position).max() ?? 0) + 1)
        pins.append(placeholder)
        do {
            let pin = try await api.createPin(type: type, itemID: id)
            pins.removeAll { $0.id == placeholder.id || $0.id == pin.id }
            pins.append(pin)
            lastError = nil
            if type == .issue { await loadIssues() }
        } catch {
            pins.removeAll { $0.id == placeholder.id }
            lastError = error.userMessage
        }
    }

    public func unpin(_ type: PinnedItemType, _ id: String) async {
        let previous = pins
        pins.removeAll { $0.itemType == type && $0.itemID == id }
        do {
            try await api.deletePin(type: type, itemID: id)
            lastError = nil
        } catch {
            pins = previous
            lastError = error.userMessage
        }
    }

    /// Moves pins like `List.onMove` and saves the new order.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) async {
        var ordered = sortedPins
        let moving = source.sorted().map { ordered[$0] }
        for index in source.sorted(by: >) { ordered.remove(at: index) }
        let insertAt = destination - source.filter { $0 < destination }.count
        ordered.insert(contentsOf: moving, at: max(0, min(insertAt, ordered.count)))
        let previous = pins
        pins = ordered.enumerated().map { index, pin in
            var copy = pin
            copy.position = Double(index + 1)
            return copy
        }
        do {
            try await api.reorderPins(pins)
        } catch {
            pins = previous
            lastError = error.userMessage
        }
    }

    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "pin":
            await refresh()
        case "issue":
            if let issue = event.decodePayload(Issue.self, at: "issue"), issues[issue.id] != nil {
                issues[issue.id] = issue
            } else if event.type == "issue:deleted", let id = event.payload?["issue_id"]?.stringValue {
                issues[id] = nil
            }
        default:
            break
        }
    }

    private func loadIssues() async {
        let ids = pins.filter { $0.itemType == .issue }.map(\.itemID)
        guard !ids.isEmpty else {
            issues = [:]
            return
        }
        var query = IssueQuery()
        query.ids = ids
        query.limit = ids.count
        guard let list = try? await api.issues(query) else { return }
        issues = Dictionary(list.issues.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
