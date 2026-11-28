import Foundation
import Observation

/// A parent's sub-issues, grouped into ordered stages like the web's
/// sub-issue section: staged groups ascending, then the unstaged group.
/// Reordering moves a sub-issue to another stage, which is the order the
/// server enforces (a later stage waits until earlier ones close).
@MainActor
@Observable
public final class SubIssuesStore {
    public struct StageGroup: Identifiable, Hashable, Sendable {
        /// `nil` is the unstaged group.
        public var stage: Int?
        public var issues: [Issue]
        public var id: String { stage.map { "stage-\($0)" } ?? "unstaged" }
    }

    public let parentID: String
    public private(set) var children: [Issue] = []
    public private(set) var isLoaded = false
    public private(set) var mutationError: String?

    private let api: APIClient
    private let onIssueChanged: @MainActor (Issue) -> Void

    public init(api: APIClient, parentID: String, onIssueChanged: @escaping @MainActor (Issue) -> Void = { _ in }) {
        self.api = api
        self.parentID = parentID
        self.onIssueChanged = onIssueChanged
    }

    /// Done counts closed-as-done children only; cancelled ones count toward the total, as on web.
    public var doneCount: Int { children.filter { $0.status == .done || $0.statusCategory == .done }.count }
    public var progress: Double { children.isEmpty ? 0 : Double(doneCount) / Double(children.count) }
    public var isStaged: Bool { children.contains { $0.stage != nil } }
    public var maxStage: Int { children.compactMap(\.stage).max() ?? 0 }

    public var groups: [StageGroup] { Self.group(children) }

    static func group(_ children: [Issue]) -> [StageGroup] {
        let staged = Dictionary(grouping: children.filter { $0.stage != nil }, by: { $0.stage! })
        var groups = staged.keys.sorted().map { StageGroup(stage: $0, issues: staged[$0]!.sorted { $0.number < $1.number }) }
        let unstaged = children.filter { $0.stage == nil }.sorted { $0.number < $1.number }
        if !unstaged.isEmpty { groups.append(StageGroup(stage: nil, issues: unstaged)) }
        return groups
    }

    public func refresh() async {
        do {
            children = try await api.childIssues(parentID: parentID)
            isLoaded = true
        } catch is CancellationError {
        } catch {
            if !isLoaded { mutationError = error.userMessage }
        }
    }

    /// Creates a sub-issue under this parent, optionally in a stage.
    @discardableResult
    public func create(title: String, stage: Int? = nil, assignee: ActorRef? = nil) async -> Issue? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        mutationError = nil
        do {
            let created = try await api.createIssue(CreateIssueRequest(title: trimmed, assignee: assignee, parentIssueID: parentID))
            var result = created
            if let stage {
                var request = UpdateIssueRequest()
                request.stage = .set(stage)
                result = try await api.updateIssue(id: created.id, request)
            }
            upsert(result)
            return result
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    /// Makes an existing issue a sub-issue of this parent.
    public func adopt(issueID: String) async {
        guard issueID != parentID, !children.contains(where: { $0.id == issueID }) else { return }
        var request = UpdateIssueRequest()
        request.parentIssueID = .set(parentID)
        await write(issueID, request)
    }

    /// Detaches a sub-issue from this parent (the issue itself stays).
    public func remove(_ child: Issue) async {
        var request = UpdateIssueRequest()
        request.parentIssueID = .clear
        let previous = children
        children.removeAll { $0.id == child.id }
        do {
            let updated = try await api.updateIssue(id: child.id, request)
            onIssueChanged(updated)
        } catch {
            children = previous
            mutationError = error.userMessage
        }
    }

    public func setStage(_ stage: Int?, for child: Issue) async {
        guard child.stage != stage else { return }
        var request = UpdateIssueRequest()
        request.stage = stage.map(FieldUpdate.set) ?? .clear
        if let index = children.firstIndex(where: { $0.id == child.id }) { children[index].stage = stage }
        await write(child.id, request, rollback: child)
    }

    public func setStatus(_ status: IssueStatus, for child: Issue) async {
        await write(child.id, UpdateIssueRequest(status: status), rollback: child)
    }

    /// Moves rows within the flattened, grouped list (as `List.onMove`
    /// reports it). A row dropped among another stage's rows joins that stage.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) async {
        let flat = groups.flatMap(\.issues)
        guard let from = source.first, flat.indices.contains(from) else { return }
        let moving = flat[from]
        // `List.onMove` semantics: remove the rows, insert them before `destination`.
        let moved = source.map { flat[$0] }
        var reordered = flat.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertAt = destination - source.filter { $0 < destination }.count
        reordered.insert(contentsOf: moved, at: min(max(insertAt, 0), reordered.count))
        guard let landed = reordered.firstIndex(where: { $0.id == moving.id }) else { return }
        let target = Self.stage(forRowAt: landed, in: reordered, moving: moving)
        await setStage(target, for: moving)
    }

    /// The stage a moved row adopts: its new upper neighbour's, else its lower neighbour's.
    static func stage(forRowAt index: Int, in rows: [Issue], moving: Issue) -> Int? {
        if index > 0 { return rows[index - 1].stage }
        if index + 1 < rows.count { return rows[index + 1].stage }
        return moving.stage
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        switch event.type {
        case "issue:created", "issue:updated":
            guard let issue = event.decodePayload(Issue.self, at: "issue") else { return }
            if issue.parentIssueID == parentID {
                upsert(issue)
            } else if children.contains(where: { $0.id == issue.id }) {
                children.removeAll { $0.id == issue.id }
            }
        case "issue:deleted":
            let id = event.payload?["issue_id"]?.stringValue ?? event.payload?["issue"]?["id"]?.stringValue
            children.removeAll { $0.id == id }
        default:
            break
        }
    }

    private func upsert(_ issue: Issue) {
        if let index = children.firstIndex(where: { $0.id == issue.id }) {
            children[index] = issue
        } else {
            children.append(issue)
        }
    }

    private func write(_ id: String, _ request: UpdateIssueRequest, rollback: Issue? = nil) async {
        mutationError = nil
        do {
            let updated = try await api.updateIssue(id: id, request)
            if updated.parentIssueID == parentID { upsert(updated) } else { children.removeAll { $0.id == id } }
            onIssueChanged(updated)
        } catch {
            if let rollback { upsert(rollback) }
            mutationError = error.userMessage
        }
    }
}

/// Debounced issue search for the blocker, parent and sub-issue pickers.
@MainActor
@Observable
public final class IssueSearchStore {
    public var query = ""
    public private(set) var results: [Issue] = []
    public private(set) var isSearching = false

    private let api: APIClient
    /// Issues the picker must not offer (the issue itself, current blockers…).
    private let excluded: Set<String>

    public init(api: APIClient, excluding excluded: Set<String> = []) {
        self.api = api
        self.excluded = excluded
    }

    /// Runs the search for the current query. Call from `.task(id: query)`;
    /// the sleep debounces typing and cancellation drops stale answers.
    public func search(debounce: Duration = .milliseconds(250)) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            return
        }
        do {
            try await Task.sleep(for: debounce)
            isSearching = true
            defer { isSearching = false }
            let found = try await api.searchIssues(trimmed)
            results = found.filter { !excluded.contains($0.id) }
        } catch {
            // Cancelled by the next keystroke, or a failed search: keep the last results.
        }
    }
}
