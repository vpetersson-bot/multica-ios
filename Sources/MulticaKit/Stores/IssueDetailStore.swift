import Foundation
import Observation

@MainActor
@Observable
public final class IssueDetailStore {
    public let issueID: String
    public private(set) var issue: LoadState<Issue> = .idle
    public private(set) var timeline: [TimelineEntry] = []
    public private(set) var isSendingComment = false
    public private(set) var mutationError: String?

    private let api: APIClient
    /// Called with every authoritative issue the server returns, so lists can patch themselves.
    private let onIssueChanged: @MainActor (Issue) -> Void

    public init(api: APIClient, issueID: String, onIssueChanged: @escaping @MainActor (Issue) -> Void = { _ in }) {
        self.api = api
        self.issueID = issueID
        self.onIssueChanged = onIssueChanged
    }

    /// Top-level comments and activity, oldest first.
    public var rootEntries: [TimelineEntry] {
        timeline.filter { $0.parentID == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    public func replies(to entry: TimelineEntry) -> [TimelineEntry] {
        timeline.filter { $0.parentID == entry.id }.sorted { $0.createdAt < $1.createdAt }
    }

    public func refresh() async {
        if issue.value == nil { issue = .loading }
        do {
            async let issue = api.issue(id: issueID)
            async let timeline = api.timeline(issueID: issueID)
            self.issue = .loaded(try await issue)
            self.timeline = (try? await timeline) ?? self.timeline
        } catch is CancellationError {
        } catch {
            if issue.value == nil { issue = .failed(error.userMessage) }
        }
    }

    public func update(_ request: UpdateIssueRequest) async {
        mutationError = nil
        do {
            let updated = try await api.updateIssue(id: issueID, request)
            issue = .loaded(updated)
            onIssueChanged(updated)
            await refreshTimeline()
        } catch {
            mutationError = error.userMessage
        }
    }

    public func setStatus(_ status: IssueStatus) async { await update(UpdateIssueRequest(status: status)) }
    public func setPriority(_ priority: IssuePriority) async { await update(UpdateIssueRequest(priority: priority)) }

    public func setAssignee(_ assignee: ActorRef?) async {
        var request = UpdateIssueRequest()
        request.assignee = assignee.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setProject(_ projectID: String?) async {
        var request = UpdateIssueRequest()
        request.projectID = projectID.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    public func setDueDate(_ dueDate: String?) async {
        var request = UpdateIssueRequest()
        request.dueDate = dueDate.map(FieldUpdate.set) ?? .clear
        await update(request)
    }

    /// Posts a comment. Returns false (and keeps the draft with the caller) on failure.
    @discardableResult
    public func addComment(_ content: String, parentID: String? = nil) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        isSendingComment = true
        defer { isSendingComment = false }
        do {
            _ = try await api.createComment(issueID: issueID, CreateCommentRequest(content: trimmed, parentID: parentID))
            await refreshTimeline()
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        let eventIssueID =
            event.payload?["issue"]?["id"]?.stringValue
            ?? event.payload?["comment"]?["issue_id"]?.stringValue
            ?? event.payload?["issue_id"]?.stringValue
        guard eventIssueID == issueID else { return }
        switch event.domain {
        case "issue":
            if event.type == "issue:deleted" {
                issue = .failed(localized("This issue was deleted."))
            } else if let updated = event.decodePayload(Issue.self, at: "issue") {
                issue = .loaded(updated)
                await refreshTimeline()
            } else {
                await refresh()
            }
        case "comment", "activity", "reaction", "issue_labels":
            await refresh()
        default:
            break
        }
    }

    private func refreshTimeline() async {
        if let entries = try? await api.timeline(issueID: issueID) { timeline = entries }
    }
}
